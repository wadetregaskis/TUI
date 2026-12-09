//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputCapture+LineBuffering.swift
//
//  Standard output line-buffered while it is a pipe: the one place TUI names
//  the C library's `stdout`, in a file of its own for glibc's sake.
//
//  Created by Wade Tregaskis
//  License: MIT

// glibc declares `stdout` a mutable global (`extern FILE *stdout`), and Swift 6
// won't name one through a plain import: "reference to var 'stdout' is not
// concurrency-safe". Apple's SDK and Musl declare it so Swift can. The
// `@preconcurrency` import lets Swift name it, `@unsafe` says the import is
// unsafe (without it, strict memory safety warns), and the file holds nothing
// else, so the import reaches no other code.
#if canImport(Glibc)
    @unsafe @preconcurrency import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

// As OutputCapture.swift: no capture on wasip1, and Windows has its own.
#if !canImport(WASILibc) && !os(Windows)

extension OutputCapture {
    /// Makes the C library's standard output line-buffered: it buffers a pipe
    /// in blocks, which would hold a `print` back until a block filled.
    static func lineBufferStandardOutput() {
        // `unsafe`: the stream is a raw `FILE` pointer, and on glibc reading
        // the global is unchecked for races. Nothing races it: the C library
        // sets `stdout` before `main`, and neither TUI nor the C library
        // assigns it after.
        _ = unsafe setvbuf(stdout, nil, _IOLBF, 0)
    }
}

#endif
