//  🖥️ TUI — A Terminal UI framework for Swift
//  Pipe+NotInherited.swift
//
//  A pipe for talking to one child process, which no other child inherits an
//  end of.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

#if !canImport(WASILibc)

extension Pipe {
    /// A pipe to hand one end of to a `Process`, neither end inherited by any
    /// other child the program starts meanwhile.
    ///
    /// A reader sees the end of a pipe once every copy of the end written to is
    /// closed. On Linux, Foundation closes in a child the descriptors it found
    /// open just before it started it, so a pipe another thread made in between
    /// was inherited: the child it was made for never saw its input end, nor
    /// the program its output, until the other child exited. Closed on `exec`,
    /// the ends are no child's but the one a `Process` puts them in the
    /// standard streams of, which a copy of a descriptor stays open for.
    package static func notInherited() -> Pipe {
        let pipe = Pipe()
        #if !os(Windows)
            for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] {
                _ = fcntl(end.fileDescriptor, F_SETFD, FD_CLOEXEC)
            }
        #endif
        return pipe
    }
}

#endif
