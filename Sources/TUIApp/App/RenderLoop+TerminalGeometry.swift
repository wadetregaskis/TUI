//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderLoop+TerminalGeometry.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The terminal's size and cell geometry, each frame

/// Separate from `RenderLoop.swift` because that file is at its length limit,
/// the bargain `RenderLoop+Scene.swift` and `RenderLoop+TerminalColors.swift`
/// make too; it is why ``publishTerminalGeometry(into:width:height:)`` is not
/// `fileprivate`.
extension RenderLoop {
    /// Publishes the terminal's size and its cell's geometry, as the terminal
    /// reports them this frame, at the root of the environment — `environment`,
    /// and on a frame that holds a window behind the one in front, the
    /// environment that window starts from (``windowBaseEnvironment``), from
    /// the one reading.
    ///
    /// The size (`width` × `height` cells) is the true screen, so an overlay —
    /// a `Picker`'s drop-down — can size to the visible area. Unlike a
    /// context's `availableHeight`, which a ScrollView inflates to a tall
    /// measure budget, it is set once at the root and never overridden, so it
    /// survives intact however deep the consumer sits.
    ///
    /// The aspect keeps an image undistorted and a centred ramp round;
    /// terminals that don't report their pixel size keep the 2.0 default (or a
    /// `.imageCellAspect(_:)` override deeper in the tree). The undivided pixel
    /// size is what an image transmitted to the terminal's own graphics
    /// protocol is resampled to, and in points — where the host's pixels are
    /// measured (``CellPointsCalibration``) — what an image's natural size is
    /// counted in. A capability, not part of the protocol every
    /// host must implement: see `CellGeometryReporting`.
    ///
    /// BEFORE ``invalidateCacheIfEnvironmentChanged(environment:)``, which is
    /// the point: a font change moves the geometry, and a resize the size, with
    /// nothing a memo keys on moving — a view in a frame of its own size is
    /// offered the same cells at every terminal size — so the snapshot has to
    /// see them. Each was published inside `renderContent`, after the snapshot
    /// had been taken, and a memoised row that read one went on drawing for the
    /// terminal before the change.
    func publishTerminalGeometry(into environment: inout EnvironmentValues, width: Int, height: Int) {
        // Asked of the terminal once — each is an `ioctl` — for both.
        let geometry = terminal as? any CellGeometryReporting
        let reading = TerminalGeometryReading(
            width: width, height: height, cellAspect: geometry?.cellPixelAspect(),
            cellPixels: geometry?.cellPixelSize())
        environment.publish(reading)
        windowBaseEnvironment?.publish(reading)
    }

    /// Forgets what the screen shows: the writer's rows, and every layer's
    /// model of what it placed there. The part of ``invalidateDiffCache()`` a
    /// frame that finds the terminal resized owes before the signal is seen,
    /// here and not `private` for the reason the file's note gives.
    func invalidateScreen() {
        diffWriter.invalidate()
        // The screen is thrown away, so what the hairline layer says is on it
        // is not to be trusted either: its strips go, and every line is placed
        // again by the next frame.
        hairlines.invalidate()
        picturesUnderText.invalidate()
        classicPictures.invalidate()
        sixelPictures.invalidate()
    }

    /// Invalidates the diff cache, forcing a full repaint on the next render,
    /// and immediately re-asks tmux and the terminal for their current
    /// capabilities and colours.
    func invalidateDiffCache() {
        invalidateDiffCache(debounceProbes: false)
    }

    /// Invalidates the diff cache, forcing a full repaint on the next render,
    /// and re-asks tmux and the terminal for their current capabilities and
    /// colours. Pass `debounceProbes: true` on `SIGWINCH` / resize bursts so a
    /// window-edge drag collapses to one trailing-edge exchange.
    func invalidateDiffCache(debounceProbes: Bool) {
        invalidateScreen()
        if debounceProbes {
            resizeProbeDebouncer.schedule { [weak self] in self?.runResizeProbes() }
        } else {
            resizeProbeDebouncer.cancel()
            runResizeProbes()
        }
    }

    /// Runs the capability and colour probes owed after a screen invalidation
    /// (`SIGWINCH`, resumed suspend, or tmux client-change hook).
    func runResizeProbes() {
        // A SIGWINCH is also our signal that the tmux CLIENT may have changed —
        // either a real resize (attaching from a different-sized terminal), or
        // the synthetic one our tmux hooks send for a SAME-size attach/detach
        // (see `TerminalHost.installTmuxClientChangeHooks`). Re-ask tmux which
        // terminals are watching — asynchronously: frames keep rendering with
        // the previous answer, and if the new one differs the screen is fully
        // invalidated and redrawn when it lands.
        clientCapabilities.refresh()
        // And for the same reason the COLOURS may be a different terminal's: the
        // screen is thrown away on a resize, on a resumed suspend, and on the
        // client change those hooks turn into a SIGWINCH. Ask again — written
        // and not waited for, and not asked at all of a terminal that has never
        // said anything about its colours unless this is tmux, where the client
        // that was silent may not be the client attached now. See
        // `TerminalColorRequester`.
        colorQueries.screenInvalidated(terminalHasAnswered: terminalColors.hasAnsweredAboutColors)
    }
}

/// Collapses a burst of resize signals (`SIGWINCH` or in-band resize reports)
/// into a single trailing-edge capability and colour probe once resizes pause
/// for ``delayNanos`` (150 ms by default).
@MainActor
internal final class ResizeProbeDebouncer {
    /// Trailing-edge silence window for resize bursts: 150 ms. Long enough to
    /// collapse a continuous window-edge drag into one exchange, short enough
    /// that a standalone tmux client-change `SIGWINCH` is answered promptly.
    static let defaultDelayNanos: UInt64 = 150_000_000

    /// Injectable silence window for tests.
    var delayNanos: UInt64

    private var generation = 0
    private var pendingTask: Task<Void, Never>?

    init(delayNanos: UInt64 = defaultDelayNanos) {
        self.delayNanos = delayNanos
    }

    /// Whether a debounced probe is waiting to fire, for tests to settle on.
    var isPendingForTesting: Bool { pendingTask != nil }

    /// Schedules `action` to run after ``delayNanos`` with no further calls.
    func schedule(_ action: @escaping @MainActor () -> Void) {
        guard delayNanos > 0 else {
            cancel()
            action()
            return
        }
        generation &+= 1
        let expected = generation
        let delay = delayNanos
        pendingTask?.cancel()
        pendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self, !Task.isCancelled, self.generation == expected else { return }
            self.pendingTask = nil
            action()
        }
    }

    /// Cancels any pending debounced probe.
    func cancel() {
        generation &+= 1
        pendingTask?.cancel()
        pendingTask = nil
    }
}

/// One frame's reading of the terminal's size and cell geometry.
private struct TerminalGeometryReading {
    let width: Int
    let height: Int
    let cellAspect: Double?
    let cellPixels: TerminalCellPixels?
}

@MainActor
extension EnvironmentValues {
    /// Publishes `reading` at the root of the environment.
    fileprivate mutating func publish(_ reading: TerminalGeometryReading) {
        terminalWidth = reading.width
        terminalHeight = reading.height
        if let cellAspect = reading.cellAspect {
            imageCellAspect = cellAspect
        }
        if let cellPixels = reading.cellPixels {
            publishCell(pixels: cellPixels, calibration: TerminalClient.cellPointsCalibration)
        }
    }
}
