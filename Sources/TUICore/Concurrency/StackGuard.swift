//  🖥️ TUI — A Terminal UI framework for Swift
//  StackGuard.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif os(Windows)
    import WinSDK
#endif

#if os(WASI)
    import CWASIStack  // the linker's stack bounds, which only C can read
#endif

import Foundation  // FileHandle, to read the procfs files the Linux bounds come from

// Measured 2026-11-01: `MainActor.assumeIsolated` traps on another thread, and
// `setrlimit(RLIMIT_STACK)` grows the main stack. SwiftUI's depth limit:
// Tools/SwiftUIProbes/Depth limit (nesting), macOS 15. WebAssembly stack
// overruns seen under WasmKit, 2026-11-09.
/// A run-time guard against overflowing the call stack during deep view
/// nesting.
///
/// The measure/render pass recurses once per view-nesting level (each level is
/// several stack frames — a container, its modifiers, the composite descent).
/// A pathologically deep tree therefore grows the C stack without bound and, on
/// a normal 8 MB main-thread stack, hits the guard page and `SIGSEGV`s — an
/// uncatchable crash that also skips terminal restore.
///
/// `StackGuard` replaces that hard crash with graceful truncation: the measure
/// funnel and the draw's way down (a composite's `body`, an `AnyView`) ask
/// ``hasHeadroom()`` before recursing another level, and when the remaining stack
/// falls under ``reserveBytes`` they stop descending and answer for a notice
/// instead (`DepthLimit`, in `TUIView`). The measurement is against the *actual*
/// remaining stack, not an arbitrary depth cap, so it adapts to the thread's real
/// stack size and the tree's real per-level cost.
///
/// Not a bigger stack. `@MainActor` code cannot be moved to a thread with a
/// larger one: `MainActor.assumeIsolated` traps there (measured),
/// and anything that got round that would lose the thread-locals observation
/// tracking reads. On Darwin `setrlimit(RLIMIT_STACK)` does grow the running main
/// thread's stack, to 64 MiB at most, while `pthread_get_stacksize_np` goes on
/// saying 8 (measured, the same day: 16 MiB of recursion lives with it and dies
/// without). That gives Linux nothing, where a pool thread drains the main actor,
/// and it is inherited by every process the app starts; and SwiftUI is no deeper,
/// its process dying between 1,000 and 2,000 levels of the same `VStack`
/// (measured on macOS 15).
///
/// ## Thread correctness
///
/// The bound and the stack pointer it's compared against must come from the
/// *same* thread. `@MainActor` does **not** deliver that on its own: it pins
/// work to the main *actor*, which is only the main *thread* while the main
/// actor's executor happens to be the main queue.
///
/// On Linux that holds only until the first suspension point. Measured on
/// Swift 6.3.3 (aarch64) with a plain `async main` executable — no test
/// harness involved:
///
///     BEFORE-AWAIT: isMainThread=true   stack=0xffffc8eea000-0xffffc8f0b000 [stack]
///     AFTER-AWAIT:  isMainThread=false  stack=0xffff8dfd0000-0xffff8e7d0000 (anon, 8 MB)
///
/// After the first `await` the main actor is drained by a cooperative pool
/// thread with its own, unrelated stack. A single process-wide bound seeded
/// from the main thread is therefore *wrong* for every frame an app renders,
/// because `App.run()` is `async` and awaits inside its loop: the pool
/// thread's stack sits far below the main stack's floor, so a main-seeded
/// guard reports "no headroom" forever and every child measures to zero —
/// a blank screen, not a crash.
///
/// So the bound is established for **whichever thread is actually running**,
/// and re-established whenever the recursion turns up on a different one. The
/// cache holds the running thread's whole usable stack extent, which makes
/// "am I still on the thread this bound describes?" a range check on the
/// stack pointer we already had to read — no thread-local lookup.
///
/// That matters: a `pthread_getspecific` design was measured at +1.14 ns per
/// call (2.25 vs 1.10 ns), landing as +2–5% per frame on measure-heavy trees,
/// because the guard sits atop every `measureChild` and every composite's draw.
/// The range check costs one extra compare against a value in the same cache
/// line.
///
/// - Note: Re-establishing the bound reads `/proc/self/maps` on Linux, which
///   measured 276 µs. That is paid once per thread *change*, not once per
///   thread and not per call — and the main actor does not necessarily settle
///   on one thread: with the cooperative pool kept busy, 3 distinct threads
///   drained it across 40 iterations, alternating frame to frame. In that
///   regime the cost is ~3.4% of an 8 ms frame, which is the same order as the
///   `pthread_getspecific` design this replaced. The Example app's render
///   resumes onto the loop thread and re-derived 0 times across 20 loaded
///   frames, so the alternating case is possible rather than typical. If it
///   ever shows up in a profile, caching two extents instead of one is the
///   cheap answer.
///
/// - Important: Callers must be synchronous. The probe takes the address of a
///   local, which in a function that has been inlined into an `async` frame is
///   in the task allocator — the heap — not the machine stack. The answer
///   would then describe the wrong region entirely. Every caller in this
///   package (`measureChild`, `renderToBuffer`) is synchronous.
///
/// ## WebAssembly
///
/// wasm32 has one thread and one stack, a region of linear memory the linker
/// lays out: it grows down from `__stack_high` to `__stack_low`, the program's
/// data lies below it, and nothing stops a frame from going past the end. A
/// stack that runs out there is not a crash but memory corruption: with the
/// guard off, the deep-tree tests ended in "indirect call to null element",
/// "out of bounds memory access" and a trap in the metadata cache (under
/// WasmKit). The linker's own symbols give the bounds exactly, through a
/// small C shim (`CWASIStack`); wasm-ld's default stack is one 64 KiB page,
/// which is why the reserve there is a share of the stack
/// (``wasmStackExtent(low:high:)``).
package enum StackGuard {
    /// Stack to keep in reserve below the guard point (bytes). Must comfortably
    /// exceed the deepest non-recursive work that still has to complete once the
    /// guard trips — rendering a leaf, encoding a line, building the placeholder
    /// — plus several levels of slack (the guard is polled every few frames of
    /// descent, not every byte). 256 KB on an 8 MB stack costs ~3% of depth and
    /// leaves a wide margin.
    package static let reserveBytes: UInt = 256 * 1024

    /// One thread's usable stack, as the guard needs to see it.
    ///
    /// ``low``..<``high`` is the whole extent the stack may occupy — used to
    /// recognise "still the same thread" — and ``floor`` is ``low`` raised by
    /// ``reserveBytes``, the point descent must stop at.
    struct StackExtent: Equatable, Sendable {
        var low: UInt
        var floor: UInt
        var high: UInt

        /// No thread measured yet. `high == 0` fails the fast path's range
        /// check, so the first ask always goes and establishes real bounds.
        static let unseeded = Self(low: 0, floor: 0, high: 0)

        /// The guard has given up for good. The fast path's
        /// `sp > floor && sp < high` is then true for any real address, so
        /// ``hasHeadroom()`` always says yes, exactly as it did before this
        /// guard existed.
        ///
        /// Only ever reached after ``maxDerivationFailures`` consecutive
        /// failures to establish bounds — never on a single miss. A lone
        /// failure is usually transient (fd exhaustion while opening procfs),
        /// and latching on it would disarm the guard for the whole process,
        /// on every thread, for the rest of its life.
        static let disabled = Self(low: 0, floor: 0, high: .max)
    }

    /// The extent of the thread the recursion was last seen on.
    ///
    /// `@MainActor`-isolated: the measure/render recursion is `@MainActor` by
    /// architecture, so the actor serialises every read and write here. That
    /// is what makes a plain mutable cache safe — the isolation is doing
    /// mutual exclusion, *not* (as it once was) promising a particular thread.
    @MainActor
    static var cachedExtent: StackExtent = .unseeded

    /// How many times the guard has stopped a descent since the process
    /// started.
    ///
    /// Diagnostic, for harnesses that need to know whether the tree they just
    /// rendered is the whole tree — a profile or a benchmark of a truncated
    /// tree is not a measurement of the scenario, and is otherwise very hard to
    /// notice: the frame just comes back with a row less, and faster.
    ///
    /// Costs the hot path nothing: ``hasHeadroom()`` only ever answers `false`
    /// from its out-of-line slow path, so the counter lives there. A `false`
    /// from `hasHeadroomUncounted()` stops no descent, and is not counted.
    @MainActor
    package static var truncationCount = 0

    /// How many times one walk stops before it starts stopping sooner: a page
    /// that reaches the limit stops a handful of times, a dozen or two with its
    /// re-measures, and a view that holds itself twice would stop 2^depth times.
    package static let stopsBeforeNarrowing = 64

    /// How many times this walk has stopped, or `nil` outside a walk begun with
    /// ``beginWalk()``.
    @MainActor
    private static var stopsThisWalk: Int?

    /// What ``noteStop()`` moved the running thread's floor from, while it has
    /// moved it.
    @MainActor
    private static var floorBeforeNarrowing: UInt?

    /// Begins a walk that ``noteStop()`` bounds, giving back whatever the last
    /// one narrowed. For the run loop, around every walk of the scene.
    @MainActor
    package static func beginWalk() {
        endWalk()
        stopsThisWalk = 0
    }

    /// Ends a walk ``noteStop()`` bounded, with its floor put back: a draw with
    /// nothing to end its walk does not narrow, and stops where the stack ends.
    @MainActor
    package static func endWalk() {
        stopsThisWalk = nil
        if let floor = floorBeforeNarrowing {
            floorBeforeNarrowing = nil
            cachedExtent.floor = floor
        }
    }

    /// Counts a stop that cut the tree short, and past ``stopsBeforeNarrowing``
    /// halves the stack the walk may still use below this point.
    ///
    /// The guard bounds how deep a descent goes, not how many there are: a view
    /// that holds itself twice has 2^depth of them, and its first frame would
    /// never end, in an app whose input is read by the same stuck loop. Raising
    /// the floor costs the path that never gets here nothing, and each stop after
    /// the first narrowing halves what is left, so the walk is over in a few more.
    @MainActor
    package static func noteStop() {
        guard let stops = stopsThisWalk else { return }
        stopsThisWalk = stops + 1
        if stops >= stopsBeforeNarrowing { narrowFloor() }
    }

    /// Counts a stop of a walk that reads through views to learn what they hold
    /// (a stack taking a view apart into its members), which narrows the walk
    /// straight away.
    ///
    /// Such a walk returns before its answer is drawn, giving its stack back, so
    /// the draw of what it stopped at starts another from nearly where this one
    /// started, and the descent makes little headway. Each costs a whole stack of
    /// bodies: `ForEach { ForEach { … } }` with no end took 25 s for 1.6 MB of
    /// debug stack with 64 of them allowed. Only a chain of such views past the
    /// limit gets here, so nothing else is cut sooner for it.
    @MainActor
    package static func noteReadThroughStop() {
        guard stopsThisWalk != nil else { return }
        narrowFloor()
    }

    /// Halves the stack the walk may still use below this point, until
    /// ``endWalk()``.
    @MainActor
    private static func narrowFloor() {
        let stackPointer = currentStackPointer()
        let extent = cachedExtent
        guard extent != .disabled, stackPointer >= extent.low, stackPointer < extent.high else { return }
        if floorBeforeNarrowing == nil { floorBeforeNarrowing = extent.floor }
        cachedExtent.floor = max(extent.floor, stackPointer + (extent.high - stackPointer) / 2)
    }

    /// Consecutive failures to establish bounds. Reset by any success.
    @MainActor
    static var derivationFailures = 0

    /// How many consecutive failures before the guard latches ``StackExtent/disabled``.
    ///
    /// Not 1: the derivation reads procfs, which can fail transiently (EMFILE
    /// while opening it), and one such moment must not cost the guard for the
    /// rest of the process. Not unbounded either: where procfs is genuinely
    /// unreadable — a `hidepid=2` mount — retrying forever would put a failed
    /// `open` on every one of the hundreds of thousands of guard calls per
    /// frame. A handful of retries distinguishes the two.
    static let maxDerivationFailures = 4

    /// The address of a local: the stack pointer, near enough — what the
    /// guard compares against its floor.
    ///
    /// NOT `@MainActor`, and that is the point of it being a function of its
    /// own. Written inline in a `@MainActor` function, the closure that
    /// `withUnsafeMutablePointer` takes is isolated to the main actor too, and
    /// Swift 6 checks the executor on entry to such a closure when it is
    /// handed to a function of a module not built in Swift 6 mode — the
    /// standard library's (SE-0423): `swift_task_isCurrentExecutor`, through
    /// `Actor.unownedExecutor` and `MainActor.shared`, on every guard call —
    /// every measure and every render. A nonisolated function's closure is
    /// nonisolated, and inlined into an isolated caller it stays so: no check
    /// (6.2.4, -O, read in the assembly). Inlined, so the local is in the
    /// caller's frame as it was.
    @inline(__always)
    package static func currentStackPointer() -> UInt {
        var probe: UInt = 0
        return withUnsafeMutablePointer(to: &probe) { UInt(bitPattern: $0) }
    }

    /// Whether there is enough stack left to safely recurse another level.
    ///
    /// The hot path is a stack-pointer read and two compares against adjacent
    /// fields of the cache: above the floor, and below the top of the stack
    /// that floor belongs to. Both must hold — the second is what stops a
    /// bound from one thread being applied to another's stack pointer.
    @inline(__always)
    @MainActor
    package static func hasHeadroom() -> Bool {
        let stackPointer = currentStackPointer()
        let extent = cachedExtent
        // The stack grows DOWN: more recursion → lower addresses. Headroom
        // remains while the pointer is still above the reserved floor AND
        // still inside the stack that floor was computed for.
        if stackPointer > extent.floor && stackPointer < extent.high { return true }
        return headroomSlowPath(stackPointer: stackPointer, countsTruncation: true)
    }

    /// ``hasHeadroom()`` for a caller whose `false` gives up work that can be
    /// done without — not a descent: the same answer, not counted in
    /// ``truncationCount``, which counts only trees cut short.
    ///
    /// The per-pass memos' value hash asks this before it opens an existential:
    /// a value too deep to hash goes unhashed, and the measure that asked for
    /// the hash descends anyway, under its own guard, which counts if IT stops.
    @inline(__always)
    @MainActor
    package static func hasHeadroomUncounted() -> Bool {
        let stackPointer = currentStackPointer()
        let extent = cachedExtent
        if stackPointer > extent.floor && stackPointer < extent.high { return true }
        return headroomSlowPath(stackPointer: stackPointer, countsTruncation: false)
    }

    /// The floor ``hasHeadroomUncounted()`` compares the stack pointer with on
    /// the running thread, for a caller that makes the comparison itself,
    /// later and off the main actor — `currentStackPointer() > floor` — but on
    /// this thread, synchronously under this call: the value hash, whose steps
    /// are nonisolated. `UInt.max` when there is no headroom here already, so
    /// every comparison fails; 0 when the guard is off, so none does.
    @MainActor
    package static func uncountedFloor() -> UInt {
        hasHeadroomUncounted() ? cachedExtent.floor : .max
    }

    /// The out-of-line half of ``hasHeadroom()``: either genuinely out of
    /// stack, or on a thread the cache does not describe. A `false` is counted
    /// in ``truncationCount`` when `countsTruncation`.
    ///
    /// Deliberately not inlined — it is the cold path, and keeping the
    /// procfs read out of the caller keeps the hot path small enough to inline
    /// into every `measureChild` and every composite's draw.
    @MainActor
    private static func headroomSlowPath(stackPointer: UInt, countsTruncation: Bool) -> Bool {
        // Checked before the containment test below, not after: `disabled`
        // spans the whole address space, so it would satisfy that test and
        // return `false` — inverting "the guard is off" into "nothing has
        // headroom", a permanently blank screen.
        if cachedExtent == .disabled { return true }
        // Inside the extent we already know about, but at or below its floor:
        // this is the guard doing its job on the expected thread.
        if stackPointer >= cachedExtent.low && stackPointer < cachedExtent.high {
            if countsTruncation { truncationCount += 1 }
            return false
        }
        // Outside it — a different thread than last time (or the very first
        // ask). Establish this thread's bounds and answer against those.
        guard let extent = currentThreadExtent(stackPointer: stackPointer) else {
            // Fail OPEN, and — crucially — do not cache that. Caching it would
            // make one bad moment absorbing: `disabled` satisfies the fast
            // path for every address, so the slow path would never run again
            // and bounds would never be re-derived, on any thread, ever.
            derivationFailures += 1
            if derivationFailures >= maxDerivationFailures { cachedExtent = .disabled }
            return true
        }
        derivationFailures = 0
        cachedExtent = extent
        floorBeforeNarrowing = nil
        let headroom = stackPointer > extent.floor && stackPointer < extent.high
        if !headroom && countsTruncation { truncationCount += 1 }
        return headroom
    }

    /// The stack bounds of the thread `stackPointer` was taken on, or `nil`
    /// when the platform cannot report them (which disables the guard).
    @MainActor
    static func currentThreadExtent(stackPointer: UInt) -> StackExtent? {
        #if canImport(Darwin)
            // Both calls take a pthread, so they answer for whatever thread is
            // asking — no main-thread assumption needed on this platform.
            // `pthread_get_stackaddr_np` returns the stack BASE (highest
            // address); the stack grows down from there for `stacksize` bytes.
            let thread = unsafe pthread_self()
            let base = unsafe UInt(bitPattern: pthread_get_stackaddr_np(thread))
            let size = unsafe UInt(pthread_get_stacksize_np(thread))
            guard base > size else { return nil }
            return extent(low: base - size, high: base)
        #elseif canImport(Glibc) || canImport(Musl)
            // Asked of the KERNEL, not of pthread. The pthread route needs
            // `pthread_getattr_np`, a GNU extension Swift's Glibc overlay does
            // not surface — the Linux build failed outright on "cannot find
            // 'pthread_getattr_np' in scope" (still true on 6.3.3) — and there
            // is no portable non-GNU equivalent that yields a thread's stack
            // bounds.
            //
            // procfs describes every mapping, is there on every Linux (glibc
            // and musl alike), and needs nothing but Foundation. Which mapping
            // is *this* thread's stack is settled by the stack pointer we were
            // handed: the one containing it.
            guard let maps = readProcFile("/proc/self/maps"),
                let limits = readProcFile("/proc/self/limits")
            else { return nil }
            return linuxStackExtent(maps: maps, limits: limits, stackPointer: stackPointer)
        #elseif os(WASI)
            // One stack for the whole program, whatever is asking.
            return wasmStackExtent(low: UInt(tui_wasm_stack_low()), high: UInt(tui_wasm_stack_high()))
        #elseif os(Windows)
            // The calling thread's whole reservation, its guard pages at the
            // low end included, which the reserve above them stands clear of.
            // A Windows thread has 1 MiB unless its creator asked for more, so
            // the reserve leaves three quarters of a default stack to descend.
            var low: ULONG_PTR = 0
            var high: ULONG_PTR = 0
            unsafe GetCurrentThreadStackLimits(&low, &high)
            guard high > low else { return nil }
            return extent(low: UInt(low), high: UInt(high))
        #else
            return nil  // unknown platform → guard disabled
        #endif
    }

    /// WebAssembly's stack, from the linker's bounds, its reserve a quarter of
    /// the stack where that is less than ``reserveBytes``.
    ///
    /// wasm-ld's default stack is 64 KiB, a quarter of the native reserve, and
    /// an app links with a bigger one only if it asks (`-z stack-size=…`, as
    /// the browser demo does). The native reserve would put that stack's floor
    /// above its top: every descent refused, a blank page. A quarter is room
    /// enough, because a wasm frame keeps its locals in the engine's registers
    /// and puts on this stack only what has its address taken.
    ///
    /// Not tied to the platform, so the arithmetic is tested everywhere.
    static func wasmStackExtent(low: UInt, high: UInt) -> StackExtent? {
        guard high > low else { return nil }
        let reserve: UInt = min(reserveBytes, (high - low) / 4)
        return StackExtent(low: low, floor: low + reserve, high: high)
    }

    /// Builds an extent from raw bounds, reserving ``reserveBytes`` above the
    /// low end.
    ///
    /// A stack smaller than the reserve yields a floor at or above `high`, so
    /// the guard trips on the first ask and the recursion truncates
    /// immediately. That is the honest answer — there genuinely is no room to
    /// descend — and it fails CLOSED, where returning `nil` here would fail
    /// open and hand back the `SIGSEGV` this type exists to prevent.
    private static func extent(low: UInt, high: UInt) -> StackExtent? {
        let (floor, overflowed) = low.addingReportingOverflow(reserveBytes)
        guard !overflowed else { return nil }
        return StackExtent(low: low, floor: floor, high: high)
    }

    /// Reads a procfs file whole.
    ///
    /// To EOF rather than by size, and not via `String(contentsOfFile:)`: a
    /// procfs file reports `st_size` 0, so anything that sizes the read first
    /// comes back empty.
    private static func readProcFile(_ path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.readToEnd() else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The stack extent of the thread whose stack pointer is `stackPointer`,
    /// from the two procfs files that describe the process. `nil` when the
    /// mapping cannot be found or the bounds cannot be established, which
    /// disables the guard.
    ///
    /// Takes the file *contents* rather than reading them, so the parsing —
    /// the part with the edge cases — is testable on any platform, including
    /// the macOS where it never runs.
    ///
    /// Which mapping is the running thread's stack is decided by containment:
    /// the one whose address range holds `stackPointer`. The two kinds of
    /// stack a thread can be on then need opposite treatment:
    ///
    /// - The **process main stack** is the mapping tagged `[stack]`. It is
    ///   grow-down, so its LOW address is emphatically *not* the floor — it
    ///   only extends as far as the stack has actually been touched, sitting a
    ///   page or two under the current stack pointer, and taking it as the
    ///   floor would trip the guard immediately and truncate every nested
    ///   view. The real floor is `high - RLIMIT_STACK`, precisely the kernel's
    ///   own rule for how far that stack may grow (`acct_stack_growth` refuses
    ///   a fault once `vm_end - address` exceeds `RLIMIT_STACK`).
    /// - A **pthread stack** — which is where the main actor ends up on Linux
    ///   after the first suspension point — is an ordinary anonymous mapping,
    ///   carrying no tag of any kind. It is allocated at full size up front
    ///   and never grows, so its LOW address *is* the floor and `RLIMIT_STACK`
    ///   is irrelevant to it.
    ///
    /// The limit is the soft `RLIMIT_STACK`, read out of `/proc` rather than
    /// through `getrlimit` because that call's Swift signature differs between
    /// the Glibc and Musl overlays (the resource argument is an imported enum
    /// on one and an `Int32` on the other), and this branch cannot be
    /// compile-checked from macOS.
    static func linuxStackExtent(maps: String, limits: String, stackPointer: UInt) -> StackExtent? {
        // "7ffd0d3f0000-7ffd0d411000 rw-p 00000000 00:00 0    [stack]"
        var low: UInt?
        var high: UInt?
        var isMainStack = false
        // The end of the mapping immediately below the one we settle on. procfs
        // lists mappings in ascending address order, so simply carrying the
        // previous line's high address forward lands on it; `max` keeps that
        // true even if some kernel ever stopped sorting.
        var mappingBelowEnd: UInt = 0
        for line in maps.split(separator: "\n") {
            guard let range = line.split(separator: " ", maxSplits: 1).first,
                let dash = range.firstIndex(of: "-"),
                let lineLow = UInt(range[range.startIndex..<dash], radix: 16),
                let lineHigh = UInt(range[range.index(after: dash)...], radix: 16)
            else { continue }  // a malformed line is skipped, not fatal
            guard stackPointer >= lineLow && stackPointer < lineHigh else {
                if lineHigh <= stackPointer { mappingBelowEnd = max(mappingBelowEnd, lineHigh) }
                continue
            }
            low = lineLow
            high = lineHigh
            isMainStack = line.hasSuffix("[stack]")
            break
        }
        guard let low, let high else { return nil }  // no mapping holds it
        guard isMainStack else { return extent(low: low, high: high) }

        // "Max stack size            8388608              unlimited            bytes"
        // The name column holds spaces, so match the prefix and split the rest;
        // "unlimited" parses as nil — a stack with no limit is bounded only by
        // what it would run into, which is exactly what `growthLimit` is.
        var limit: UInt?
        for line in limits.split(separator: "\n") where line.hasPrefix("Max stack size") {
            limit = line.dropFirst("Max stack size".count)
                .split(separator: " ", omittingEmptySubsequences: true)
                .first
                .flatMap { UInt($0) }
            break
        }

        // Two independent bounds on how far the main stack may grow down; the
        // real floor is whichever binds FIRST, i.e. the higher address.
        //
        // `RLIMIT_STACK` alone is not enough, and trusting it alone is a way to
        // hand back the SIGSEGV this type exists to prevent. The kernel keeps
        // thread stacks clear of the main stack by choosing `mmap_base` from
        // the limit in force at *exec*; a process may raise the soft limit
        // afterwards (the hard limit is commonly `unlimited`), and then
        // `/proc/self/limits` reports the new value while the layout still
        // reflects the old one. The window `[high - limit, high)` then spans
        // address space that other threads' stacks already occupy — and since
        // `hasHeadroom()` reads "inside the extent" as "still the same
        // thread", a pool thread's stack pointer would look like plenty of
        // main-stack headroom at any depth.
        //
        // The mapping immediately below is a hard wall by construction: the
        // stack cannot grow into it, and the kernel refuses to grow within
        // `stack_guard_gap` of it. Bounding by that cannot swallow another
        // mapping, and it is also what makes an unlimited `RLIMIT_STACK`
        // answerable instead of unknowable.
        let growthLimit = mappingBelowEnd > 0 ? mappingBelowEnd + stackGuardGapBytes : nil
        let rlimitLow = limit.flatMap { $0 > 0 && high > $0 ? high - $0 : nil }
        guard let bound = [growthLimit, rlimitLow].compactMap({ $0 }).max() else { return nil }
        // Never report a low bound above the stack pointer it was derived for.
        // `RLIMIT_STACK` can be *lowered* after the stack has already grown
        // past the new limit, which puts `rlimitLow` above the live pointer.
        // The extent would then exclude the very thread it describes, so
        // `hasHeadroom()` would miss both its fast path and its containment
        // check and re-read procfs on *every* call — 276 µs apiece — for the
        // life of the process. Clamping keeps the extent self-consistent; the
        // floor still lands above the pointer, so the guard trips and the
        // recursion truncates, which is the right answer for a stack that is
        // genuinely past its limit.
        return extent(low: min(bound, stackPointer), high: high)
    }

    /// The gap Linux keeps between the main stack and the mapping below it —
    /// `stack_guard_gap`, 256 pages (`mm/mmap.c`). The stack faults rather
    /// than grows once it comes within this distance, so the usable floor sits
    /// a gap above the neighbour, not flush against it.
    ///
    /// Read from the live page size rather than assuming 4 KB: arm64 kernels
    /// are commonly built with 16 KB or 64 KB pages, where assuming the
    /// smallest would place the floor up to 15 MB below the real fault point.
    static var stackGuardGapBytes: UInt {
        #if canImport(Glibc) || canImport(Musl)
            let pageSize = sysconf(Int32(_SC_PAGESIZE))
            return pageSize > 0 ? UInt(pageSize) * 256 : 256 * 4096
        #else
            return 256 * 4096
        #endif
    }
}
