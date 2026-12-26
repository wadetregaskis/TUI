//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldContentRenderer.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Text Field Content Renderer

/// Shared rendering logic for text input fields (TextField, SecureField).
///
/// Both TextField and SecureField share identical rendering patterns for
/// prompt display, cursor positioning, horizontal scrolling, and selection
/// highlighting. The only difference is how characters are displayed:
/// TextField shows the actual text, SecureField shows bullet characters.
///
/// This renderer extracts that shared logic. The caller provides a
/// `displayCharacter` closure that maps text indices to display characters.
/// Its selection colours are the substrate's (``FieldTextLayout``), which the
/// screen's own selection draws in too.
@MainActor
struct TextFieldContentRenderer: FieldTextLayout {

    /// The prompt view shown when the field is empty and unfocused.
    let prompt: Text?

    /// Whether the field is disabled.
    let isDisabled: Bool

    /// Returns the display character for a given index in the text.
    /// For TextField: the actual character. For SecureField: a bullet.
    /// Maps one character of the text to the character actually drawn — itself
    /// for a `TextField`, a bullet for a `SecureField`.
    ///
    /// Takes the CHARACTER, not its index, and that is not a style preference.
    /// The index form was resolved as `text[text.index(text.startIndex,
    /// offsetBy: index)]`, an O(index) grapheme walk, and three loops call it
    /// once per character — so a field cost O(n²) grapheme steps in its own
    /// text, on every render, plus once per mouse event and so once per drag
    /// motion. Taking the character lets every loop walk the string ONCE,
    /// sequentially, and materialises no array to do it.
    let displayCharacter: (Character) -> Character

    /// The field's surface, or `nil` for a `.plain` field that draws none.
    /// See ``TextFieldStyle``.
    var surface: Color?

    /// The entered text's colour, or `nil` to use the palette foreground: what
    /// ``statedContentForeground(for:in:)`` reads from the field's environment.
    /// The cursor, selection, and (dim) prompt keep their own colours.
    var contentForeground: Color?

    // Probe: Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out.
    /// The colour stated for a field's entered text in `environment`, or `nil`
    /// for the palette foreground: a `.style(.control(control))` cascade
    /// foreground, else the ``View/foregroundStyle(_:)-(S)`` in force, as
    /// SwiftUI's TextField and SecureField take it (measured on macOS 15.8).
    /// The order is a `Text`'s: a cascade entry wins over the environment's
    /// style. A field's text is one colour, so a ramp gives its representative.
    /// A container's default for the text it holds — a form value's secondary
    /// tier — is not the app's, and the field keeps its own colour under it
    /// (``EnvironmentValues/statedForegroundStyle``).
    static func statedContentForeground(for control: ControlKind, in environment: EnvironmentValues) -> Color? {
        environment.styleCascade.resolve(for: [.all, .text, .control(control)]).foreground
            ?? environment.statedForegroundStyle?.representative
    }

    /// How fast the caret animates: the speed set for the text cursor, which a
    /// field reads from its environment as
    /// `indicatorAnimationSpeeds.speed(for: .textCursor)`.
    ///
    /// Held here rather than handed to `buildContent`, which already takes as many
    /// arguments as a function should. `.automatic` is also what a field under no
    /// setting has.
    var cursorSpeed: IndicatorAnimationSpeed = .automatic

    /// Whether the field appears active, which a field reads from its environment
    /// as `appearsActive`. Where it does not, the caret holds still, dimmed — see
    /// ``computeCursorCycle(baseColor:over:animation:speed:cursorTimer:timing:appearsActive:)``.
    ///
    /// Held here for the reason ``cursorSpeed`` is.
    var appearsActive: Bool = true

    // Decisions B2: every piece of text is a tier heavier under bold legibility.
    /// The legibility weight the field draws under (`\.legibilityWeight`):
    /// under ``LegibilityWeight/bold`` its text — what was typed, the prompt,
    /// the character under the caret — is a tier heavier, as every piece of
    /// text is. A field's text is always plain, so that is
    /// bold; the chrome around it, the caps and the `▾`, is not text.
    ///
    /// Held here for the reason ``cursorSpeed`` is.
    var legibilityWeight: LegibilityWeight?

    /// How the prompt is spelled: as the field's context spells every `Text`
    /// (``RenderContext/textSpelling``), since the prompt is a `Text` drawn
    /// here in a context of its own. What was typed is never spelled.
    ///
    /// Held here for the reason ``cursorSpeed`` is.
    var promptSpelling = TextSpelling.asWritten

    /// The field's environment when a prompt is about to be drawn, so a keyed
    /// or formatted placeholder resolves in the subtree's `\.locale`,
    /// `\.calendar`, `\.timeZone` and `\.textCase`.
    var promptEnvironment: EnvironmentValues?

    /// The redaction the field's context is under, which the prompt is drawn
    /// through as any `Text` in that context is: a redacted field's prompt is
    /// a skeleton too, not the one readable thing in it.
    var promptRedaction = RedactionReasons()

    /// The entered-text foreground, resolved to a concrete colour. A
    /// `.style(.control(.textField))` override may be a *semantic* colour (e.g.
    /// `.palette.accent`); resolving it against the palette here keeps a
    /// semantic value from reaching ``ANSIRenderer``, which traps on
    /// `.semantic`. A concrete colour resolves to itself.
    private func resolvedContentForeground(_ palette: any Palette) -> Color {
        (contentForeground ?? palette.foreground).resolve(with: palette)
    }

    // MARK: - Content Building

    /// A field's rendered line, plus the caret cells the run loop can advance
    /// on its own.
    ///
    /// `caret` is positioned relative to the *content* — column 0 is the first
    /// content cell — so the caller shifts it by whatever chrome it draws
    /// around the field before attaching it to a buffer. It is `nil` when there
    /// is nothing to animate: an unfocused field, or `.textCursor(.none)`.
    struct FieldContent {
        let line: String
        let caret: AnimatedCellRun?

        /// The cells owing a blend, in the CONTENT's own coordinates — the same
        /// frame ``caret`` is in, so the two callers shift both by the one
        /// `chrome.leadingCells` they already shift the caret by.
        ///
        /// A field's ink is the style cascade's, which an app may have faded
        /// (`.style(.control(.textField)) { $0.foreground = .red.opacity(0.5) }`), and its
        /// field surface comes from a palette slot a theme may have faded. Neither
        /// could travel out of here before: `FieldContent` carried a finished line
        /// and a caret, so the alpha had nowhere to ride and was spent on the
        /// escape instead.
        let claims: [OpacityRegion]

        /// The column the insertion point is on, in the content's own
        /// coordinates, whether or not a caret is drawn there (none is over a
        /// selection); `nil` where the line has no insertion point, or it is
        /// scrolled out of the window.
        let insertionColumn: Int?

        /// The horizontal scroll offset, in cells, that was actually drawn.
        let scrollStart: Int

        init(
            line: String, caret: AnimatedCellRun? = nil, claims: [OpacityRegion] = [],
            insertionColumn: Int? = nil, scrollStart: Int = 0
        ) {
            self.line = line
            self.caret = caret
            self.claims = claims
            self.insertionColumn = insertionColumn
            self.scrollStart = scrollStart
        }
    }

    /// Builds the complete field content based on current state.
    func buildContent(
        text: String,
        cursorPosition: Int,
        selectionRange: Range<Int>?,
        isFocused: Bool,
        palette: any Palette,
        cursorStyle: TextCursorStyle,
        cursorTimer: CursorTimer?,
        cursorTiming: IndicatorCycleTiming? = nil,
        contentWidth: Int,
        keptScroll: Int? = nil
    ) -> FieldContent {
        let isEmpty = text.isEmpty
        // The palette's field surface (the tab-strip tone): palette-aware, so
        // light palettes get a light field. The old fixed accent-dim tint
        // multiplied toward black, rendering dark-on-light fields unreadable.
        //
        // `nil` under `.textFieldStyle(.plain)`, and deliberately nil rather
        // than the palette's background: emitting NO background is what lets
        // the text take the colour of whatever is behind the field, the way
        // ordinary text in a tinted container does.
        let backgroundColor = surface

        if isEmpty, prompt != nil {
            // SwiftUI (and AppKit) keep the placeholder visible in a focused
            // empty field — it only disappears once there is something to
            // read. So the focused-and-empty case renders the prompt too, just
            // with the caret sitting on it; only typing displaces it.
            guard isFocused else {
                return weighted(
                    buildPromptContent(palette: palette, background: backgroundColor, width: contentWidth))
            }
            return weighted(buildTextWithCursor(
                text: promptString(),
                cursorPosition: 0,
                selectionRange: nil,
                palette: palette,
                cursorStyle: cursorStyle,
                cursorTimer: cursorTimer,
                cursorTiming: cursorTiming,
                background: backgroundColor,
                width: contentWidth,
                foregroundOverride: Self.promptColor(palette: palette, on: backgroundColor),
                // The PROMPT is never masked, so it draws itself even under a
                // secure field's bullet mapping.
                displayOverride: { $0 }
            ))
        } else if isFocused {
            return weighted(buildTextWithCursor(
                text: text,
                cursorPosition: cursorPosition,
                selectionRange: selectionRange,
                palette: palette,
                cursorStyle: cursorStyle,
                cursorTimer: cursorTimer,
                cursorTiming: cursorTiming,
                background: backgroundColor,
                width: contentWidth,
                keptScroll: keptScroll
            ))
        } else {
            return weighted(buildTextContent(
                text: text,
                palette: palette,
                background: backgroundColor,
                width: contentWidth
            ))
        }
    }

    /// `content` as the field's ``legibilityWeight`` draws it: its line and
    /// every frame of its caret bold under ``LegibilityWeight/bold``, and as it
    /// is otherwise. Whole frames, the caret's own glyph with them: the caret
    /// is drawn in a stated colour, which no terminal brightens for bold.
    func weighted(_ content: FieldContent) -> FieldContent {
        guard legibilityWeight.drawsPlainBold else { return content }
        return FieldContent(
            line: ANSIRenderer.applyPersistentBold(content.line), caret: content.caret?.drawnBold(),
            claims: content.claims, insertionColumn: content.insertionColumn,
            scrollStart: content.scrollStart)
    }

    // Opacity as composition §26.1: the opaque-bytes, alpha-in-a-claim pairing.
    /// The coalescing accumulator a focused field's cells are written into:
    /// consecutive same-coloured cells become ONE escape run, and each run leaves
    /// behind the claim its colours owe.
    ///
    /// A type rather than six locals and two closures, because it is one thing —
    /// and because the two halves have to agree: the bytes state the OPAQUE
    /// spelling and the claim carries the real alpha, the pairing every painted
    /// colour uses, and keeping them in one `flush` is what stops them drifting.
    ///
    /// Claims are per RUN rather than one rectangle for the field, because a
    /// focused field's cells genuinely differ: the selection's FIELD is opaque by
    /// construction (`selectionColors` goes through `opacity(_:over:)`), its text is
    /// `readableText(on:)` — a palette slot, floored, carrying that slot's alpha —
    /// and the entered text's are the style cascade's. One rectangle would fade the
    /// highlight along with the text. The run boundaries are already the colour
    /// boundaries — that is what the coalescing is for — so this costs nothing
    /// beyond remembering the column each run opened at.
    ///
    /// Internal rather than private: a `TextEditor`'s rows are written into it too,
    /// for the same reason and with the same out-of-band caret.
    struct RunAccumulator {
        /// The finished line so far.
        private(set) var line = ""

        /// The claims of every run flushed so far, in content coordinates.
        private(set) var claims: [OpacityRegion] = []

        private var text = ""
        private var ink: Color
        private var field: Color?
        private var isReversed = false
        /// What the open run draws beside its colours, or `nil` for nothing: an
        /// editor's styled text (``CellDecoration``).
        private var decoration: CellDecoration?
        private var start = 0
        private var isOpen = false
        /// The frame's introducers, each look's derived once, or `nil` to
        /// derive each run's (``RunIntroducers``).
        private let introducers: RunIntroducers?

        init(ink: Color, field: Color?, introducers: RunIntroducers? = nil) {
            self.ink = ink
            self.field = field
            self.introducers = introducers
        }

        /// Closes the open run.
        ///
        /// - Parameter column: The column of the next cell to be written, which is
        ///   what `outputCells` holds at every point a run opens or flushes — the
        ///   same invariant `emitCaret` builds its own run's `offsetX` from.
        mutating func flush(atColumn column: Int) {
            guard isOpen else { return }
            let look = RunIntroducers.Look(ink: ink, field: field, isReversed: isReversed, decoration: decoration)
            // Written into the line as `ANSIRenderer.wrap` spells a run, its
            // introducer, text and reset, without making that string first.
            if let introducer = introducers.map({ $0.introducer(for: look) }) ?? RunIntroducers.derive(look) {
                line += introducer
                line += text
                line += ANSIRenderer.reset
            } else {
                line += text
            }
            claims +=
                OpacityRegion.claim(
                    offsetX: start, width: column - start, height: 1, ink: ink, field: field)
                .map { [$0] } ?? []
            text.removeAll(keepingCapacity: true)
            isOpen = false
        }

        /// Adds one cell, opening a new run where the colours — or whether they are
        /// exchanged — change.
        ///
        /// - Parameter reversed: Whether the pair is stated beside an SGR 7, which a
        ///   selection whose highlight cannot be measured is
        ///   (``FieldSelectionStyle``). Part of a run's identity, not a decoration on
        ///   it: a reversed cell and a plain one in the same two colours paint
        ///   opposite pictures.
        /// - Parameter decoration: What the cell draws beside its colours, or
        ///   `nil` for nothing. A run closes where it changes, as where a colour
        ///   does.
        mutating func append(
            _ piece: Character, ink: Color, field: Color?, reversed: Bool = false,
            decoration: CellDecoration? = nil, atColumn column: Int
        ) {
            if isOpen,
                ink != self.ink || field != self.field || reversed != isReversed || decoration != self.decoration
            {
                flush(atColumn: column)
            }
            if !isOpen {
                (self.ink, self.field, isReversed, self.decoration) = (ink, field, reversed, decoration)
                (start, isOpen) = (column, true)
            }
            text.append(piece)
        }

        /// Bytes that are not a run: the caret's own self-contained chunk, which is
        /// styled by the frame builder and claims nothing (see ``caretSetup``).
        mutating func appendVerbatim(_ chunk: String) {
            line += chunk
        }
    }

    // MARK: - Cell Metrics

    // H-48: a character with no width of its own is drawn as a one-cell stand-in.
    /// The per-character display widths, in terminal cells, for `text`.
    ///
    /// The *display* character decides the width — a `SecureField` bullet is
    /// one cell however wide the hidden character is, and a character with no
    /// width of its own is drawn as a one-cell stand-in
    /// (``TextFieldHandler/displayCharacter(_:)``), so the floor at one cell
    /// here is a cell the row really takes. Everything that lays the
    /// field out (rendering, horizontal scroll, click-to-caret mapping) must
    /// use these same widths, or a wide character (emoji, CJK) desynchronises
    /// the field's width from its neighbours and its hit regions — the combo
    /// disclosure drifting off its click target was exactly that.
    nonisolated static func displayCellWidths(
        of text: String, displayCharacter: (Character) -> Character
    ) -> [Int] {
        var widths: [Int] = []
        widths.reserveCapacity(text.count)
        for character in text {
            widths.append(max(1, displayCharacter(character).terminalWidth))
        }
        return widths
    }

    /// The least horizontal scroll offset, in cells, that shows the caret:
    /// the caret on the field's last cell, reserving one cell for the caret
    /// itself. The inverse lives in
    /// ``TextFieldHandler/characterIndex(forColumn:contentWidth:displayWidths:)``.
    nonisolated static func scrollCells(cursorCellX: Int, caretCells: Int = 1, width: Int) -> Int {
        let w = max(1, width)
        return max(0, cursorCellX + min(caretCells, w) - w)
    }

    /// The scroll offset that shows the caret having moved no further from
    /// `kept`, the offset last drawn, than it must: back to the caret where
    /// that is before it, on to ``scrollCells(cursorCellX:caretCells:width:)``
    /// where the caret is past the last cell, and never past the text's end
    /// and the caret's cell after it, so that text deleted there brings the
    /// rest back in. With nothing kept, the least offset that shows the caret.
    ///
    /// The offset was that least one on every frame, the caret on the last
    /// cell of a field scrolled at all: a press, which moves the caret, moved
    /// the text under the pointer, so a double-click's second press and a
    /// drag's first step met other text than the first press had.
    nonisolated static func scrollCells(
        cursorCellX: Int, caretCells: Int = 1, width: Int, textCells: Int, keeping kept: Int?
    ) -> Int {
        let least = scrollCells(cursorCellX: cursorCellX, caretCells: caretCells, width: width)
        guard let kept else { return least }
        let furthest = max(least, textCells + 1 - max(1, width))
        return min(max(least, min(kept, cursorCellX)), furthest)
    }

    // MARK: - Prompt

    /// A clean context for measuring and drawing a placeholder `Text`, keeping
    /// the field's locale, calendar, time zone, localization service and text
    /// case while stripping container layout limits and interactive services.
    static func promptContext(
        from environment: EnvironmentValues?, spelling: TextSpelling, availableHeight: Int
    ) -> RenderContext {
        guard var env = environment else {
            var context = RenderContext(availableWidth: 0, availableHeight: availableHeight)
            context.textSpelling = spelling
            return context
        }
        env.lineLimit = .unlimited
        env.multilineTextAlignment = .leading
        env.truncationMode = .tail
        env.redactionReasons = []
        env.focusManager = nil
        env.mouseEventDispatcher = nil
        env.textRenderer = nil
        var context = RenderContext(availableWidth: 0, availableHeight: availableHeight, environment: env)
        context.textSpelling = spelling
        return context
    }

    /// The prompt's plain text, or `""` when there is no prompt: drawn on one
    /// line as wide as it is — the caller cuts it to the field — rather than
    /// on a fixed 100 cells, which hid the rest of a prompt in a field wider
    /// than that.
    func promptString() -> String {
        guard let prompt else { return "" }
        if let plain = prompt.plainSingleLinePrompt(
            environment: promptEnvironment, spelling: promptSpelling)
        {
            return promptRedaction.redacting(plain)
        }
        var context = Self.promptContext(from: promptEnvironment, spelling: promptSpelling, availableHeight: 1)
        context.availableWidth = measureNaturalExtent(
            prompt, along: .horizontal, proposal: ProposedViewSize(width: nil, height: 1), context: context,
            startingBudget: naturalExtentStartingBudget(forVisible: 0)
        ).width
        let buffer = TUIView.renderToBuffer(prompt, context: context)
        return promptRedaction.redacting(buffer.lines.first?.stripped ?? "")
    }

    /// Builds the prompt content for an UNFOCUSED empty field. The focused
    /// case goes through ``buildTextWithCursor`` instead, so the caret draws
    /// over the prompt using the ordinary cursor machinery.
    ///
    /// - Parameter text: The part of the prompt to draw, for a field drawing it
    ///   over several rows; `nil` for the whole prompt on one line.
    func buildPromptContent(
        palette: any Palette, background: Color?, width: Int, text: String? = nil
    ) -> FieldContent {
        let promptText = text ?? promptString()
        // Truncate and pad by CELLS, not characters — a wide glyph in the
        // prompt must not push the field wider than its neighbours.
        let (truncated, cells) = promptText.ansiAwarePrefixWithWidth(visibleCount: width)
        let paddedPrompt = truncated + String.spaces(width - cells)
        let foreground = Self.promptColor(palette: palette, on: background)
        // Not a cascade colour — `promptColor` floors `foregroundTertiary` — so
        // this arm is the second tier: a theme that faded that slot. It claims
        // anyway, and for the same reason the two unfocused arms share their
        // padding rule: they are one field in two states, and a claim on one only
        // would fade a field's text and not its placeholder.
        let line = ANSIRenderer.colorize(
            paddedPrompt, foreground: foreground.opaqueSpelling, background: background?.opaqueSpelling)
        return FieldContent(
            // Without colour a prompt reads as text somebody typed, which only its
            // quieter colour told it from. Faint says it, and italic too where faint
            // doesn't show (`TerminalClient.drawsFaint`: Warp in a light theme), by
            // the rule a disabled control is drawn by.
            line: ColorDepth.current == .noColor ? ANSIRenderer.applyPersistentDisabled(line) : line,
            claims: OpacityRegion.claim(
                width: width, height: 1, ink: foreground, field: background).map { [$0] } ?? [])
    }

    /// The placeholder's colour, floored against the surface it is drawn on.
    ///
    /// `foregroundTertiary` is derived against the PAGE, and a field is not the
    /// page — it is a surface a step off it, which is the whole point of
    /// ``Palette/liftedBackground``. Taken raw, the prompt kept the contrast it
    /// had somewhere else: on Violet it landed at 1.3:1 against the field it was
    /// actually painted on. The floor is the disabled one, not the label one —
    /// a placeholder is meant to be quieter than real content, just not
    /// invisible.
    static func promptColor(palette: any Palette, on background: Color?) -> Color {
        let tertiary = palette.foregroundTertiary.resolve(with: palette)
        guard let background else { return tertiary }
        return tertiary.ensuringRenderedContrast(
            atLeast: ViewConstants.disabledLabelContrastFloor, against: background)
    }

    // MARK: - Unfocused Text

    /// Builds text content without cursor (unfocused state), exactly `width`
    /// cells: characters from the front while they fit whole, then padding.
    func buildTextContent(
        text: String, palette: any Palette, background: Color?, width: Int
    ) -> FieldContent {
        var displayText = ""
        var cells = 0
        for source in text {
            let character = displayCharacter(source)
            let characterWidth = max(1, character.terminalWidth)
            if cells + characterWidth > width { break }
            displayText.append(character)
            cells += characterWidth
        }
        let paddedText = displayText + String.spaces(width - cells)
        let foreground =
            isDisabled ? palette.foregroundTertiary : resolvedContentForeground(palette)
        // One rectangle, exactly `width` cells, because that is what the padding
        // above guarantees — the whole content field, ink and surface together.
        return FieldContent(
            line: ANSIRenderer.colorize(
                paddedText, foreground: foreground.opaqueSpelling,
                background: background?.opaqueSpelling),
            claims: OpacityRegion.claim(
                width: width, height: 1, ink: foreground, field: background).map { [$0] } ?? [])
    }

    // MARK: - Focused Text with Cursor

    /// Builds text content with cursor at the specified position (focused state),
    /// exactly `width` cells. Implements horizontal scrolling (in CELLS) to keep
    /// the cursor visible. Selection is highlighted with accent background.
    ///
    /// All layout here is in terminal cells, not characters: a wide display
    /// character (emoji, CJK) occupies its real width, the scroll window is a
    /// cell range, and a wide character straddling either window edge renders
    /// as spaces (it can't be shown half). The block caret is one cell; over a
    /// wide character it covers the first cell and the remainder pads with
    /// spaces, so the caret never changes the field's width.
    /// Cell metrics: per-character display widths, and the end-anchored
    /// scroll window [scrollStart, windowEnd) around the caret. The click-
    /// to-caret inverse of this math lives in TextFieldHandler.
    ///
    /// `displayCharacter` is the mapping the text is DRAWN through, which is
    /// not always the field's: a secure field draws its prompt unmasked, and
    /// measured through the bullets every prompt character was one cell — a
    /// wide one then overran the field by a cell.
    private func scrollWindow(
        text: String, clampedPosition: Int, width: Int, keptScroll: Int?, displayCharacter: (Character) -> Character
    ) -> (widths: [Int], scrollStart: Int, windowEnd: Int) {
        let widths = Self.displayCellWidths(of: text, displayCharacter: displayCharacter)
        let cursorCellX = widths[0..<clampedPosition].reduce(0, +)
        let caretCells: Int
        if clampedPosition < widths.count {
            let char = text[text.index(text.startIndex, offsetBy: clampedPosition)]
            caretCells = char == "\t" ? 1 : widths[clampedPosition]
        } else {
            caretCells = 1
        }
        let scrollStart = Self.scrollCells(
            cursorCellX: cursorCellX, caretCells: caretCells, width: width, textCells: widths.reduce(0, +),
            keeping: keptScroll)
        return (widths, scrollStart, scrollStart + width)
    }

    /// A focused field's content: the text, its selection, and the caret at
    /// `cursorPosition` — or no caret, where `cursorPosition` is `nil`, for a
    /// row of a vertical field that the caret is not on. Without a caret the
    /// window starts at the first cell.
    func buildTextWithCursor(
        text: String,
        cursorPosition: Int?,
        selectionRange: Range<Int>?,
        palette: any Palette,
        cursorStyle: TextCursorStyle,
        cursorTimer: CursorTimer?,
        cursorTiming: IndicatorCycleTiming? = nil,
        background: Color?,
        width: Int,
        foregroundOverride: Color? = nil,
        displayOverride: ((Character) -> Character)? = nil,
        keptScroll: Int? = nil
    ) -> FieldContent {
        // A SecureField masks its CONTENT, never its prompt — a placeholder
        // rendered as bullets tells the user nothing.
        let displayCharacter = displayOverride ?? self.displayCharacter
        let characterCount = text.count
        let clampedPosition = cursorPosition.map { max(0, min($0, characterCount)) }
        let (widths, scrollStart, windowEnd) = scrollWindow(
            text: text, clampedPosition: clampedPosition ?? 0, width: width, keptScroll: keptScroll,
            displayCharacter: displayCharacter)

        // Build output, coalescing consecutive characters that share a colour
        // into ONE ANSI run rather than wrapping each character in its own
        // escape sequence. The per-character form was O(width) `colorize` calls
        // (each an allocation + a full `ESC[…m char ESC[0m`) plus an O(width²)
        // `result +=`; a focused field re-renders every frame for the cursor
        // blink, so this was a render-pass hot spot (~22% of the settings-form
        // profile). The cursor and the selection are the only colour
        // boundaries, so a typical field collapses to a handful of runs. The
        // visible result is identical — just fewer escape sequences.
        // Entered text honours the `.style(.control(.textField))` cascade override; the
        // cursor and selection keep their own colours.
        let textForeground = foregroundOverride ?? resolvedContentForeground(palette)
        let selection = Self.selectionColors(
            palette: palette, background: background, ink: textForeground)
        var runs = RunAccumulator(ink: textForeground, field: background)
        func flushRun() { runs.flush(atColumn: outputCells) }
        func emit(_ piece: Character, foreground: Color, background: Color?, reversed: Bool = false) {
            runs.append(
                piece, ink: foreground, field: background, reversed: reversed,
                atColumn: outputCells)
        }

        // Walks the text in cell space, clipping each element (character or
        // caret) against the scroll window: fully inside → emitted whole;
        // straddling an edge → spaces for the visible part; outside → skipped.
        var cellX = 0
        var outputCells = 0
        func emitClipped(
            _ character: Character, cells: Int, foreground: Color, background: Color?,
            reversed: Bool = false
        ) {
            let start = cellX
            let end = cellX + cells
            cellX = end
            guard end > scrollStart, start < windowEnd else { return }
            if start >= scrollStart && end <= windowEnd {
                emit(character, foreground: foreground, background: background, reversed: reversed)
                outputCells += cells
            } else {
                let visible = min(end, windowEnd) - max(start, scrollStart)
                for _ in 0..<visible {
                    emit(" ", foreground: foreground, background: background, reversed: reversed)
                }
                outputCells += visible
            }
        }

        // The caret's cells are emitted as their own self-contained styled
        // chunk — including when the blink is OFF, where they used to coalesce
        // with their neighbours. They are handed to the run loop to repaint on
        // a clock, and a frame that leaned on an escape earlier in the line
        // would take its colour from whatever the line happened to look like
        // when it was spliced in. Costs one escape pair; buys the whole cheap
        // animation path. See ``AnimatedCellRun``.
        //
        // Worked out only where there is a caret: the rows of a vertical field
        // that the caret is not on have no use for its cycle.
        //
        // Nor while text is selected, as on a Mac, which hides the insertion
        // point then: typing replaces the whole selection, so the highlight is
        // the caret, and a caret drawn in it or beside it told of an insertion
        // point that is not there. The window still follows the cursor.
        let drawsCaret = selectionRange.map(\.isEmpty) ?? true
        let setup = clampedPosition.flatMap { _ in drawsCaret ? () : nil }.map { _ in
            Self.caretSetup(
                palette: palette, background: background, textForeground: textForeground,
                cursorStyle: cursorStyle, speed: cursorSpeed, cursorTimer: cursorTimer, timing: cursorTiming,
                appearsActive: appearsActive)
        }
        var caret: AnimatedCellRun?
        var insertionColumn: Int?

        func emitCaret(cells: Int, underlying: Character, isSelected: Bool) {
            if cellX >= scrollStart, cellX < windowEnd { insertionColumn = cellX - scrollStart }
            // The scroll window is anchored so the caret is always fully inside
            // it. If that ever stops holding, fall back to the ordinary clipped
            // character rather than leave a run describing cells that are not
            // on screen — a run outliving its cells repaints, on a clock, over
            // whatever took their place.
            guard let (cycle, colors) = setup, cellX >= scrollStart, cellX + cells <= windowEnd else {
                emitClipped(
                    underlying, cells: cells,
                    foreground: isSelected ? selection.foreground : textForeground,
                    background: isSelected ? selection.background : background,
                    reversed: isSelected && selection.isReversed)
                return
            }
            let drawn = Self.caretFrames(cycle, shape: cursorStyle.shape, cells: cells, underlying: underlying, colors: colors)
            flushRun()
            runs.appendVerbatim(drawn.frames[drawn.drawnIndex])
            if cycle.isAnimating {
                caret = AnimatedCellRun(
                    offsetX: outputCells, offsetY: 0, width: cells, frames: drawn.frames,
                    frameTicks: cycle.timing.frameTicks, clock: cycle.timing.clock,
                    alpha: drawn.alpha)
            }
            (cellX, outputCells) = (cellX + cells, outputCells + cells)
        }

        for (index, source) in text.enumerated() {
            let isSelected = selectionRange.map { index >= $0.lowerBound && index < $0.upperBound } ?? false
            let char = displayCharacter(source)
            if index == clampedPosition {
                emitCaret(cells: widths[index], underlying: char, isSelected: isSelected)
                continue
            }
            emitClipped(
                char, cells: widths[index],
                foreground: isSelected ? selection.foreground : textForeground,
                background: isSelected ? selection.background : background,
                reversed: isSelected && selection.isReversed)
        }
        // The caret past the last character sits on its own cell.
        if clampedPosition == characterCount {
            emitCaret(cells: 1, underlying: " ", isSelected: false)
        }
        // Pad to exactly `width` cells.
        while outputCells < width {
            emit(" ", foreground: textForeground, background: background)
            outputCells += 1
        }
        flushRun()

        return FieldContent(
            line: runs.line, caret: caret, claims: runs.claims,
            insertionColumn: insertionColumn, scrollStart: scrollStart)
    }

    // Opacity as composition §29.2 (frames that want per-phase alpha) and §29 (the
    // breathing label, settled the same way).
    /// The caret's blink cycle and the five colours its frames pick between —
    /// everything the frames need that does not depend on where the caret landed.
    ///
    /// Its own function because ``buildTextWithCursor`` is at the body-length limit
    /// and this is the one self-contained block in it: nothing here reads the walk's
    /// state, and nothing in the walk changes it.
    ///
    /// **The caret's cells SPEND the ink's alpha instead of claiming it**, and this
    /// is the one place in the field that has to. A caret's frames disagree about
    /// alpha by construction: the blink-OFF frame draws the underlying character in
    /// the text colour, which the cascade may have faded, while the blink-ON frame
    /// draws the caret's own colour, which is opaque. One static region over those
    /// cells would fade the caret glyph along with the character — the case that
    /// genuinely wants per-phase alpha, reached by the one control that has a
    /// per-cell animation over app-coloured text.
    ///
    /// Spending is not a *guess* here, unlike a breathing label that spends the
    /// same way: a styled field PAINTS its own surface, so `background` is literally
    /// what is behind this ink and compositing over it gives the same answer the
    /// resolver would have given a claim. Only a `.plain` field — which emits no
    /// background at all — falls back to the page, and then only on the cells the
    /// caret occupies while it is visible.
    ///
    /// `speed` is the one set for the caret, which the caller reads from its
    /// environment as `indicatorAnimationSpeeds.speed(for: .textCursor)`, and
    /// `appearsActive` is the environment's `appearsActive`.
    ///
    /// Static, and shared with `TextEditor`, whose rows draw this same caret.
    ///
    /// Nine parameters: the caret's colours need five, and how it moves needs four
    /// (speed, clock, forced timing, whether the field appears active), each of
    /// which both callers already hold separately.
    static func caretSetup(
        palette: any Palette, background: Color?, textForeground: Color,
        cursorStyle: TextCursorStyle, speed: IndicatorAnimationSpeed, cursorTimer: CursorTimer?,
        timing: IndicatorCycleTiming?, appearsActive: Bool
    ) -> (cycle: CursorCycle, colors: CaretColors) {
        // The whole cycle, not just this tick's frame: the caret's cells are the
        // only thing that changes while a focused field sits still, and
        // re-rendering the screen 20 times a second to blink one cell is what
        // made an idle form cost 41% of a core. See ``CursorCycle``.
        //
        // `background ?? palette.background` is what the caret is drawn ON: a
        // `.plain` field emits no background, so the caret is over whatever holds
        // the field.
        let ground = background ?? palette.background
        let cycle = Self.computeCursorCycle(
            baseColor: palette.cursorColor, over: ground,
            animation: cursorStyle.animation, speed: speed,
            cursorTimer: cursorTimer, timing: timing, appearsActive: appearsActive)
        return (
            cycle,
            CaretColors(
                background: background,
                blockText: ground.opaqueSpelling,
                text: textForeground.spendingAlpha(over: ground),
                // A block paints the caret's own colour and punches the character out
                // of it in the ground. Where the caret's colour or the ground has no
                // RGB that pair is one nobody can check for contrast — and for a
                // translucent caret colour, below half, it is the ground itself, which
                // shows nothing (§75, §87). The block reverses the cell instead, which
                // is what the terminal's own block cursor does.
                blockReverses: palette.highlightFill(
                    palette.cursorColor.spendingAlpha(over: ground), over: ground,
                    tint: palette.cursorColor
                ).isReversed)
        )
    }

    // MARK: - The caret's cells

    /// The four colours the caret picks between, gathered so the frame builder
    /// takes one parameter rather than four.
    struct CaretColors {
        // Opacity as composition §61.2: where a faded well's alpha was lost.
        /// The field's surface, or `nil` for a plain field with none — the
        /// caret's own cells then take what is behind the field, exactly as
        /// the rest of the line does.
        ///
        /// As AUTHORED, alpha intact. ``caretCells(_:shape:cells:underlying:colors:)``
        /// spells it opaque where it paints it and reports the alpha back, so the bytes
        /// and the claim beside them come from the one colour. It used to be stored
        /// already spelled, which is where a faded well's alpha was lost.
        let background: Color?

        /// What a BLOCK caret punches its character out in. The surface where
        /// there is one; a plain field still has to name a colour, a block
        /// being opaque by definition, so it takes the palette's background.
        let blockText: Color

        let text: Color

        /// Whether a block caret reverses the cell under it instead of painting its own
        /// colour — set where that colour or the ground has no RGB, so the block would
        /// be a fill nobody can check the character against, or the ground itself.
        let blockReverses: Bool
    }

    /// Every frame of the caret's cycle, ready to hand to the run loop.
    static func caretFrames(
        _ cycle: CursorCycle,
        shape: TextCursorStyle.Shape,
        cells: Int,
        underlying: Character,
        colors: CaretColors
    ) -> Caret {
        let drawn = cycle.states.map {
            caretCells($0, shape: shape, cells: cells, underlying: underlying, colors: colors)
        }
        // One span per frame, the whole caret wide, because a caret paints its cells in
        // ONE field per frame — a block shows its own opaque colour, every other frame
        // shows the well. The ink never owes anything: every foreground the caret can
        // paint is spent or opaque already (§60, §29.3), which is why this is a field
        // statement and not a pair.
        let perFrame = drawn.map { frame in
            frame.fieldAlpha < 1
                ? [AnimatedRunAlpha.Span(start: 0, cells: cells, field: frame.fieldAlpha)]
                : []
        }
        let step = cycle.states.isEmpty ? 0 : cycle.step % cycle.states.count
        return Caret(
            frames: drawn.map(\.cells),
            drawnIndex: step < 0 ? step + cycle.states.count : step,
            alpha: perFrame.contains(where: { !$0.isEmpty })
                ? AnimatedRunAlpha(
                    perFrame: perFrame,
                    drawnIndex: step < 0 ? step + cycle.states.count : step)
                : nil)
    }

    /// A caret's cycle, the frame the render is drawing, and what its cells owe.
    ///
    /// The index comes back with the frames rather than being recomputed at each call
    /// site: the buffer's own line is drawn at it AND ``AnimatedRunAlpha/drawnIndex``
    /// is it, and two spellings of one modulo is exactly how those come apart.
    struct Caret {
        let frames: [String]
        let drawnIndex: Int
        let alpha: AnimatedRunAlpha?
    }

    /// One frame of the caret: its cells, styled, standing alone.
    ///
    /// Keeps the character beneath the caret readable wherever the shape allows:
    /// - `.block`: the character itself, in the field's background colour on a
    ///   caret-coloured block (covering a wide character whole) — explicit
    ///   palette colours, never SGR 7.
    /// - `.underscore`: the character itself, underlined (SGR 4), in the cursor
    ///   colour — universally supported.
    /// - `.bar` (and `.underscore` over a space or a WIDE character, whose
    ///   underline support is poor): the shape's standalone glyph replaces the
    ///   first cell; the remainder of a wide character pads with spaces so
    ///   nothing after it shifts. A bar caret reads as sitting BEFORE the
    ///   character, so it deliberately draws the same left-edge glyph for every
    ///   character — a combining-overlay approach was tried and rejected:
    ///   terminals compose the overlay differently per base glyph, often
    ///   near-invisibly.
    ///
    /// A blink-off frame shows the underlying character styled like its
    /// neighbours, so the cycle covers both halves of a blink and the run loop
    /// needs to know nothing about carets.
    static func caretCells(
        _ state: (visible: Bool, color: Color),
        shape: TextCursorStyle.Shape,
        cells: Int,
        underlying: Character,
        colors: CaretColors
    ) -> (cells: String, fieldAlpha: Double) {
        // The FIELD each arm paints, reported beside the bytes so the two cannot
        // disagree about which colour this frame actually put down. A caret's frames
        // disagree about it — a block shows its own opaque colour where the blink-off
        // frame shows a translucent well — which is why no one rectangle can describe
        // the cell and the alpha rides on the run instead (``AnimatedRunAlpha``).
        func owed(_ colour: Color?) -> Double {
            colour.map { OpacityRegion.opacity(of: $0.alpha) } ?? 1
        }
        // The cell as it stands WITHOUT the caret. Never a selected one: no caret
        // is drawn while text is selected.
        guard state.visible else {
            return (
                ANSIRenderer.colorize(
                    String(underlying), foreground: colors.text, background: colors.background?.opaqueSpelling),
                owed(colors.background))
        }
        switch shape {
        case .block where colors.blockReverses:
            // The caret reverses the CELL, as the terminal's own block cursor does:
            // the pair it already had, exchanged. `blockText` is the ground, which
            // stands in for a `.plain` field that states no background of its own:
            // a reversal has to name both sides.
            return (
                ANSIRenderer.colorize(
                    String(underlying), foreground: colors.text,
                    background: (colors.background ?? colors.blockText).opaqueSpelling, inverted: true),
                owed(colors.background))
        case .block:
            // Floored against the caret's CURRENT colour, per frame: the block
            // is the cursor's colour and the character is punched out of it, so
            // a palette whose caret sits near its own "text on the caret" tone
            // drew the character invisibly — and the caret pulses, so the pair
            // has to be judged at the shade actually being drawn, not once.
            // The block is the caret's OWN colour, opaque by §29.3, so this frame's
            // cells owe nothing whatever the well beneath them is.
            return (
                ANSIRenderer.colorize(
                    String(underlying),
                    foreground: colors.blockText.ensuringRenderedContrast(
                        atLeast: ViewConstants.labelContrastFloor, against: state.color),
                    background: state.color),
                owed(state.color))
        case .underscore where cells == 1 && underlying != " ":
            return (
                ANSIRenderer.colorize(
                    String(underlying), foreground: state.color,
                    background: colors.background?.opaqueSpelling,
                    underline: true),
                owed(colors.background))
        default:
            let glyph = ANSIRenderer.colorize(
                String(shape.character), foreground: state.color,
                background: colors.background?.opaqueSpelling)
            guard cells > 1 else { return (glyph, owed(colors.background)) }
            return (
                glyph
                    + ANSIRenderer.colorize(
                        String.spaces(cells - 1),
                        foreground: colors.text,
                        background: colors.background?.opaqueSpelling),
                owed(colors.background))
        }
    }

    // MARK: - Cursor State

    // Profile: Documentation/Performance/Full performance profile of Stress and the
    // Example (2026-08).md §9.
    /// Every frame of the caret's animation, plus where the clock is now.
    ///
    /// Shared by every text-input caret (``TextField``, ``SecureField``,
    /// ``TextEditor``) so one `.textCursor(_:)` setting animates identically
    /// across all of them.
    ///
    /// Building this deliberately does **not** consult the live clock — each
    /// state comes from `CursorTimer`'s static formula — which is what lets the
    /// caret's cells be handed to the run loop and advanced without rendering.
    /// See ``AnimatedCellRun``. There is no this-tick-only counterpart: one
    /// existed, `TextEditor` was its last caller, and keeping it meant a caret
    /// that read the clock and so re-rendered the whole screen 20 times a
    /// second to blink one cell.
    ///
    /// A focused text field is the most expensive idle control there is: it used
    /// to re-render the whole screen 20 times a second to blink one cell. On the
    /// Example's Forms page that was 41% of a core to emit two writes per second.
    struct CursorCycle {
        /// One caret state per frame of a full cycle.
        let states: [(visible: Bool, color: Color)]

        /// Where the clock is now — the state to draw immediately.
        let step: Int

        /// How long each state is shown, and the clock `step` is counted on: what the
        /// caret's run is built with.
        let timing: IndicatorCycleTiming

        /// Whether the caret actually moves. A `.none` animation is one frame:
        /// a still picture the ordinary render already drew.
        var isAnimating: Bool { states.count > 1 }

        /// The state to draw right now.
        var now: (visible: Bool, color: Color) { states[step % states.count] }
    }

    /// The caret's whole cycle, without reading the clock. See ``CursorCycle``.
    ///
    /// Where the field does not appear active (`appearsActive` is `false`), the
    /// cycle is one visible state at the pulse's dim end, whatever the animation.
    /// The caret is the insertion point, so it stays; what it stops doing is
    /// moving, and the dim is the cell-drawn counterpart of the hollow cursor a
    /// terminal draws in a window without focus. A still cycle leaves no run, so
    /// nothing keeps the loop waking for it.
    static func computeCursorCycle(
        baseColor: Color,
        over surface: Color,
        animation: TextCursorStyle.Animation,
        speed: IndicatorAnimationSpeed,
        cursorTimer: CursorTimer?,
        timing forced: IndicatorCycleTiming? = nil,
        appearsActive: Bool = true
    ) -> CursorCycle {
        guard appearsActive else {
            // The same dim end the pulse below reaches, spent against the field.
            let dim = baseColor.breathEnds(dimmedTo: ViewConstants.focusPulseMin, over: surface).dim
            return CursorCycle(states: [(true, dim)], step: 0, timing: forced ?? .cursorTick)
        }
        let layout = CursorTimer.cycleLayout(of: animation, speed: speed)
        // A pulse between two equal ends is a still caret. They are equal where the
        // caret's colour or the field has no RGB (`breathEnds` holds the bright end), and
        // a cycle of identical states would leave a run repainting what the render drew.
        // A blink still blinks: its states differ in whether the caret shows.
        if animation == .pulse {
            let ends = baseColor.breathEnds(dimmedTo: ViewConstants.focusPulseMin, over: surface)
            if ends.dim == ends.bright {
                return CursorCycle(states: [(true, ends.bright)], step: 0, timing: forced ?? .cursorTick)
            }
        }
        let states = (0..<layout.frameCount).map { frame in
            caretState(
                atFrame: frame, of: layout.frameCount, baseColor: baseColor, over: surface,
                animation: animation)
        }
        // A test may force the timing; nothing else sets it.
        let timing = forced ?? layout.timing
        // `step(on:)` is a plain read: unlike `blinkVisible(for:)` it does not mark
        // the frame as having consulted the clock, so a producer that uses it stays
        // replayable.
        return CursorCycle(states: states, step: timing.step(on: cursorTimer), timing: timing)
    }

    /// The caret's visibility and colour at one frame of a cycle of `frameCount`,
    /// from the static formulas rather than the live clock.
    private static func caretState(
        atFrame frame: Int, of frameCount: Int, baseColor: Color, over surface: Color,
        animation: TextCursorStyle.Animation
    ) -> (visible: Bool, color: Color) {
        switch animation {
        case .none:
            return (true, baseColor.spendingAlpha(over: surface))
        case .blink:
            return (
                CursorTimer.blinkVisible(atFrame: frame),
                baseColor.spendingAlpha(over: surface)
            )
        case .pulse:
            let phase = CursorTimer.pulsePhase(atFrame: frame, of: frameCount)
            // Blended toward the field, not toward black. Bare `opacity` fades
            // to black, which on a light palette makes the dim end of the
            // pulse a DARKER mark than the bright end rather than a fainter
            // one — the caret thickens as it "fades".
            //
            // Through `Color.breathEnds`, so BOTH ends spend a translucent cursor
            // colour's alpha against the field — the fifth copy of §29's pair, and
            // the last. `palette.cursorColor` defaults to the accent, so
            // `.tint(.red.opacity(0.5))` on a text field lerped an opaque dim end
            // toward a translucent bright one and produced a caret at alpha 139 at
            // mid-phase: neither carried nor spent, and straight into the emitter.
            let ends = baseColor.breathEnds(
                dimmedTo: ViewConstants.focusPulseMin, over: surface)
            return (true, Color.lerp(ends.dim, ends.bright, phase: phase))
        }
    }
}

extension FrameBuffer {
    // THEME-16 (2026-11-10): at 16 colours Violet's and Blue's tiers are one colour.
    /// A text input's buffer drawn faint, if `isDisabled`, wherever a control says so
    /// without colour (`fadedWithoutColor(if:greyDrawsAsEnabled:context:)`), and where
    /// the tertiary tier its text is drawn in disabled draws, at the terminal's depth,
    /// as the colour it is drawn in enabled — `text`, or the palette's foreground: at 16
    /// colours Violet's and Blue's tiers are one colour. And where
    /// `runsDrawAsLive`: a disabled editor's coloured run faded to a colour the terminal
    /// draws as its enabled one (`_TextEditorCore.RowStyling.RunFade`).
    @MainActor
    func fadedTextInput(
        if isDisabled: Bool, text: Color?, runsDrawAsLive: Bool = false, context: RenderContext
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let enabled = (text ?? palette.foreground).resolve(with: palette)
        return fadedWithoutColor(
            if: isDisabled,
            greyDrawsAsEnabled: runsDrawAsLive || context.drawsAsResting(palette.foregroundTertiary, enabled),
            context: context)
    }
}
