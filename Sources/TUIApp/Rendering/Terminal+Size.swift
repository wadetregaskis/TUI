//  🖥️ TUI — A Terminal UI framework for Swift
//  Terminal+Size.swift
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

// MARK: - Size

/// How big the terminal is: the size to draw at, the window's own grid, and
/// its cell's pixel aspect.
extension Terminal {
    // The variables winning is the owner's ruling of 2026-11-02.
    /// The size to draw at: an in-band report, then `COLUMNS` and `LINES`, each on
    /// its own axis, then what the terminal measures, then 80x24.
    ///
    /// A report comes first because a host that sends one (the browser page) starts
    /// its guest with the first size in `COLUMNS`/`LINES` and the later ones as
    /// reports. TUI doesn't ask for them, so everywhere else the variables are the
    /// last word: an export left over from a window since resized pins the size,
    /// and a SIGWINCH finds nothing to change on an axis one of them states. A
    /// report counts only while nothing newer contradicts it
    /// (``standingWindowSizeReport()``).
    ///
    /// - Returns: A tuple with width and height in characters/lines.
    func getSize() -> (width: Int, height: Int) {
        Self.size(
            reported: standingWindowSizeReport(),
            columns: terminalDimension(fromEnvironment: "COLUMNS"),
            lines: terminalDimension(fromEnvironment: "LINES"),
            measured: measuredSize())
    }

    /// The last in-band report, unless the terminal has measured differently
    /// since it came: then the window has changed with no report to say so, and
    /// the report is forgotten.
    ///
    /// A terminal can have the mode on though TUI never set it: a program that
    /// set it and was killed, or a parent sharing the terminal. One report then
    /// pinned the size for the rest of the run. A resize while the app was
    /// stopped (⌃Z) or had handed the terminal over sent its report to whatever
    /// was reading, and the app came back drawing at the old size until the
    /// window was resized again in front of it.
    ///
    /// Where nothing can be measured (wasip1, whose reports are all there is),
    /// or nothing could be when the report came, the report stands.
    func standingWindowSizeReport() -> (width: Int, height: Int)? {
        guard let reported = reportedWindowSize else { return nil }
        if let then = measuredAtWindowSizeReport, let now = measuredSize(), now != then {
            reportedWindowSize = nil
            measuredAtWindowSizeReport = nil
            return nil
        }
        return reported
    }

    /// The rule behind ``getSize()``, posed on its inputs. `measured` costs a system
    /// call, so it is asked for only if a variable leaves an axis open.
    static func size(
        reported: (width: Int, height: Int)?, columns: Int?, lines: Int?,
        measured: @autoclosure () -> (width: Int, height: Int)?
    ) -> (width: Int, height: Int) {
        if let reported { return reported }
        if let columns, let lines { return (columns, lines) }
        let measured = measured()
        return (columns ?? measured?.width ?? 80, lines ?? measured?.height ?? 24)
    }

    /// The cells the window really has, whatever `COLUMNS` and `LINES` say: what a
    /// terminal's reply in pixels, which is about the window, has to be divided by.
    func windowGrid() -> (width: Int, height: Int) {
        standingWindowSizeReport() ?? measuredSize() ?? getSize()
    }

    /// What the terminal says its size is, or `nil` where it can't say.
    func measuredSize() -> (width: Int, height: Int)? {
        // No `ioctl` on wasip1, and nothing to ask it: a wasm program has no
        // controlling terminal to measure. The environment is the whole answer
        // there, which is why a WebAssembly host has to put the size in
        // `COLUMNS`/`LINES` — see `Documentation/WebAssembly port.md`.
        #if canImport(WASILibc)
            return nil
        #elseif os(Windows)
            return StandardHandle.windowSize()
        #else
            guard let report = driverWindowReport() else { return nil }
            return (report.columns, report.rows)
        #endif
    }

    #if !canImport(WASILibc) && !os(Windows)
        /// What the terminal's driver says of its window (`TIOCGWINSZ`): its cells, more than 0 each way, and
        /// its drawable area in pixels, 0 where the terminal does not report it. `nil` where the call fails or
        /// the grid is empty. The one place the call is made, for its Glibc and Musl spelling.
        func driverWindowReport() -> (columns: Int, rows: Int, pixelWidth: Int, pixelHeight: Int)? {
            var windowSize = winsize()
            #if canImport(Glibc) || canImport(Musl)
                let result = unsafe ioctl(outputDescriptor, UInt(TIOCGWINSZ), &windowSize)
            #else
                let result = unsafe ioctl(outputDescriptor, TIOCGWINSZ, &windowSize)
            #endif
            guard result == 0 && windowSize.ws_col > 0 && windowSize.ws_row > 0 else { return nil }
            return (
                Int(windowSize.ws_col), Int(windowSize.ws_row), Int(windowSize.ws_xpixel), Int(windowSize.ws_ypixel)
            )
        }
    #endif

    #if !os(Windows)
        /// The process's environment variable `name`, or `nil` where it is unset,
        /// read through `getenv` rather than `ProcessInfo`'s dictionary copy.
        nonisolated static func environmentValue(_ name: String) -> String? {
            unsafe getenv(name).map { unsafe String(cString: $0) }
        }
    #endif

    /// An environment variable of the process's as a terminal dimension. By
    /// ``environmentValue(_:)``, avoiding `ProcessInfo`'s dictionary copy of the
    /// whole environment: this runs on every frame.
    func terminalDimension(fromEnvironment name: String) -> Int? {
        Self.environmentValue(name).flatMap(Self.terminalDimension)
    }

    /// An environment variable in `environment` as a terminal dimension, a question
    /// posed on a dictionary, as `ColorDepth.detect(environment:)` poses its own,
    /// without writing the one environment every thread reads.
    func terminalDimension(fromEnvironment name: String, in environment: [String: String]) -> Int? {
        environment[name].flatMap(Self.terminalDimension)
    }

    /// The most columns or rows a terminal is taken to have, whoever says so: a
    /// variable or an in-band report (``windowSizeReport(_:)``). A frame has a
    /// row of storage for each of its rows and a cell for each column, so
    /// `LINES=1000000000000` reserved rows until the process was killed, having
    /// drawn nothing. No window is near this.
    static let maximumDimension = 10_000

    /// `raw` as a terminal dimension, accepting only a count from 1 to
    /// ``maximumDimension``; `nil` when unparseable or outside that.
    ///
    /// Validated, not just parsed: `COLUMNS` / `LINES` are ordinary environment
    /// variables that anything may set, and `Int("0")` succeeds, so an unvalidated
    /// parse hands back a 0-row terminal, and `Int("1000000000000")` one no frame
    /// can be made for. Only a value in that range is a size; anything else leaves
    /// the axis to the terminal, and then to the 80x24 default.
    private static func terminalDimension(_ raw: String) -> Int? {
        guard let value = Int(raw), value > 0, value <= maximumDimension else { return nil }
        return value
    }

    /// The terminal cell's height-to-width ratio, derived from the window's
    /// reported pixel size, or `nil` when the terminal doesn't report it.
    ///
    /// `TIOCGWINSZ` also carries the drawable area in pixels (`ws_xpixel`,
    /// `ws_ypixel`); dividing by the cell grid gives each cell's pixel size, and
    /// their ratio is the aspect an undistorted image needs (see
    /// ``View/imageCellAspect(_:)``). Not every terminal fills these fields —
    /// some report `0` — in which case this returns `nil` and callers keep their
    /// default. This self-corrects for the terminal + font + line spacing on the
    /// terminals that do report it, without any escape-sequence round trip.
    func cellPixelAspect() -> Double? {
        #if canImport(WASILibc)
            // The pixel fields ride on the same `ioctl` the size does, so this
            // is unavailable for the same reason; callers keep their default
            // aspect, which is what they do on the terminals that report zero.
            return nil
        #elseif os(Windows)
            // The classic console's cell (`cellPixelSize()`), so a font
            // narrower than Consolas (Cascadia Mono) keeps a picture its shape;
            // elsewhere on Windows, the default.
            guard let cell = cellPixelSize(), cell.width > 0 else { return nil }
            let aspect = Double(cell.height) / Double(cell.width)
            return (aspect >= 1.0 && aspect <= 4.0) ? aspect : nil
        #else
        guard let report = driverWindowReport(), report.pixelWidth > 0, report.pixelHeight > 0 else { return nil }

        // In fractions, not `cellPixelSize()`'s whole pixels: a cell of 8.4 × 17 device pixels is not 8 × 17's shape.
        let cellWidth = Double(report.pixelWidth) / Double(report.columns)
        let cellHeight = Double(report.pixelHeight) / Double(report.rows)
        guard cellWidth > 0 else { return nil }
        let aspect = cellHeight / cellWidth
        // Guard against nonsense (a cell that's wider than tall, or absurdly
        // tall) so a misreporting terminal can't distort worse than the default.
        return (aspect >= 1.0 && aspect <= 4.0) ? aspect : nil
        #endif
    }
}
