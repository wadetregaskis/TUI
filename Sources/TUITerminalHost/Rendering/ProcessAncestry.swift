//  🖥️ TUI — A Terminal UI framework for Swift
//  ProcessAncestry.swift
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
#elseif os(Windows)
import WinSDK
#endif

/// A process's parents, as the kernel records them.
///
/// Two questions TUI asks of a process chain read it: which terminal
/// application owns a tmux client's window (``TerminalHost``), and whether the
/// person at the keyboard is on this machine at all — a chain that passes
/// through `sshd` or `mosh-server` reached the terminal over the network
/// (``SessionLocality``).
///
/// Every read is a plain system call or a `/proc` file, never a subprocess, so
/// a walk costs microseconds. A process that has exited, or that the kernel
/// will not describe to this user, reads as `nil`, and a walk that meets one
/// says so rather than guessing past it.
package enum ProcessAncestry {

    /// A process as a chain reads it: its name, and the terminal it is
    /// attached to.
    struct Link: Equatable {
        /// The kernel's short name for it (``commandName(of:)``).
        let name: String
        /// The device number of its controlling terminal — `e_tdev` on
        /// Darwin, `tty_nr` of `/proc/<pid>/stat` on Linux — or `nil` where it
        /// has none (`NODEV` on Darwin, `0` on Linux).
        let terminal: Int32?
    }

    // GNU screen measured 2026-10-07.
    /// The process that holds the terminal `chain`'s first process is
    /// attached to: the first above it attached to another terminal, or to
    /// none — the terminal emulator that draws it, or the GNU screen, tmux,
    /// `sshd` or `mosh-server` that carries it on — or `nil` where that cannot
    /// be told: the first is attached to no terminal, or no process above it
    /// is attached to another.
    ///
    /// A process's terminal is the pty its shell runs on, and the process
    /// that opened the pty's other side runs on another one, or on none: GNU
    /// screen's server runs on none and its windows' processes on the
    /// window's pty (measured, screen 4.00.03 on macOS 15: `ps`
    /// shows `SCREEN` on `??` and its window's `login` on `ttys005`). What
    /// stands further up — the shell a GUI terminal was started from, say —
    /// does not stand between the process and what draws it.
    static func terminalHolder(of chain: [Link]) -> Link? {
        guard let own = chain.first?.terminal else { return nil }
        return chain.dropFirst().first { $0.terminal != own }
    }

    /// This process's command names up to the root (``commandNames(from:limit:)``),
    /// or `nil` where they cannot be read: a WebAssembly guest has no
    /// processes to walk. Windows walks its own way (``windowsCommandNames(limit:)``).
    static func ownCommandNames() -> [String]? {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
            return commandNames(from: getpid())
        #elseif os(Windows)
            return windowsCommandNames()
        #else
            return nil
        #endif
    }

    #if os(Windows)
        /// This process's command names up to the root, on Windows: its own
        /// first, each its executable's file name less `.exe` — `sshd` for
        /// OpenSSH's `sshd.exe`, as the kernel names it elsewhere — or `nil`
        /// where the system will not list its processes.
        ///
        /// From one snapshot of every process (`CreateToolhelp32Snapshot`),
        /// which records each one's parent by id. Windows does not keep a
        /// parent alive for its children, so a parent that has exited ends the
        /// chain where it is missing; and its id may since be another
        /// process's, which can only make the chain longer, never pass over a
        /// daemon still running. A cycle, which reuse could make, ends it too.
        static func windowsCommandNames(limit: Int = 64) -> [String]? {
            let snapshot = unsafe CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPPROCESS), 0)
            guard let snapshot = unsafe snapshot, unsafe snapshot != INVALID_HANDLE_VALUE else { return nil }
            defer { unsafe CloseHandle(snapshot) }
            var processes: [DWORD: (parent: DWORD, name: String)] = [:]
            var entry = PROCESSENTRY32W()
            entry.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)
            var more = unsafe Process32FirstW(snapshot, &entry)
            while more {
                let name = withUnsafeBytes(of: entry.szExeFile) { raw in
                    unsafe String(decodingCString: raw.bindMemory(to: UInt16.self).baseAddress!, as: UTF16.self)
                }
                processes[entry.th32ProcessID] = (entry.th32ParentProcessID, name)
                more = unsafe Process32NextW(snapshot, &entry)
            }
            var names: [String] = []
            var seen: Set<DWORD> = []
            var id = GetCurrentProcessId()
            while names.count < limit, seen.insert(id).inserted, let process = processes[id] {
                names.append(process.name.lowercased().hasSuffix(".exe") ? String(process.name.dropLast(4)) : process.name)
                id = process.parent
            }
            return names.isEmpty ? nil : names
        }
    #endif

    // The walk by process id. `pid_t` is POSIX's, and wasi-libc declares it
    // too (where every read below answers `nil`: a wasm guest has no
    // processes). Windows has no walk here, and its C runtime is not where
    // `pid_t` comes from (it numbers processes with `DWORD`s), so none of this
    // is compiled there, and nothing above names a `pid_t`.
    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(WASILibc)

    /// The parent of a process, or `nil` if it has exited or is unreadable.
    static func parent(of pid: pid_t) -> pid_t? {
        #if canImport(Darwin)
            guard let info = unsafe kernelInfo(of: pid) else { return nil }
            let parent = unsafe info.kp_eproc.e_ppid
            return parent > 0 ? parent : nil
        #elseif canImport(Glibc) || canImport(Musl)
            return procStat(of: pid)?.parent
        #else
            // WebAssembly's wasip1 has no processes to walk.
            return nil
        #endif
    }

    /// The short command name the kernel keeps for a process — `p_comm` on
    /// Darwin, the `comm` field of `/proc/<pid>/stat` on Linux — or `nil` if it
    /// has exited or is unreadable.
    ///
    /// The kernel's name, not the executable's path, on purpose: it is readable
    /// for a process another user owns (the root half of `sshd-session`), where
    /// `proc_pidpath` is refused. It is cut to 15 or 16 bytes, which every name
    /// matched against it fits.
    static func commandName(of pid: pid_t) -> String? {
        #if canImport(Darwin)
            return unsafe kernelInfo(of: pid).flatMap(unsafe commandName(in:))
        #elseif canImport(Glibc) || canImport(Musl)
            return procStat(of: pid)?.name
        #else
            return nil
        #endif
    }

    /// The name and controlling terminal of a process, read together, or
    /// `nil` if it has exited or is unreadable.
    static func link(of pid: pid_t) -> Link? {
        #if canImport(Darwin)
            guard let info = unsafe kernelInfo(of: pid), let name = unsafe commandName(in: info) else { return nil }
            // `NODEV`, `(dev_t)-1`: a macro Swift does not import.
            let terminal = unsafe info.kp_eproc.e_tdev
            return Link(name: name, terminal: terminal == -1 ? nil : terminal)
        #elseif canImport(Glibc) || canImport(Musl)
            guard let stat = procStat(of: pid), let terminal = stat.terminalField else { return nil }
            return Link(name: stat.name, terminal: terminal == 0 ? nil : terminal)
        #else
            return nil
        #endif
    }

    #if canImport(Darwin)
        // `/dev/tty` measured on macOS 15.6, 2026-11-23.
        /// The path of this process's controlling terminal's own device, as
        /// `ps` names it (`/dev/ttys005`), or `nil` where it has none or the
        /// device has no name in `/dev`.
        ///
        /// Darwin only, because only Darwin needs it: there a descriptor of
        /// `/dev/tty`, the alias every process's controlling terminal has, is
        /// one `poll(2)` answers `POLLNVAL` for and `kqueue(2)` refuses
        /// (`EINVAL`), so nothing can wait on it (measured, macOS 15.6).
        /// Linux waits on `/dev/tty` like any terminal.
        package static func ownTerminalDevicePath() -> String? {
            guard let info = unsafe kernelInfo(of: getpid()) else { return nil }
            // `NODEV`, `(dev_t)-1`, as in ``link(of:)``.
            let device = unsafe info.kp_eproc.e_tdev
            guard device != -1, let name = unsafe devname(device, S_IFCHR) else { return nil }
            let leaf = unsafe String(cString: name)
            // `devname` answers "??" for a device it finds no node for.
            return leaf.isEmpty || leaf == "??" ? nil : "/dev/" + leaf
        }
    #endif

    /// The links from `pid` up to the root (``chain(from:limit:reading:)``),
    /// `pid`'s own first, or `nil` where one could not be read.
    static func links(from pid: pid_t, limit: Int = 64) -> [Link]? {
        chain(from: pid, limit: limit, reading: link(of:))
    }

    /// The command names from `pid` up to the root of the process tree,
    /// `pid`'s own first — or `nil` when a link could not be read before the
    /// root was reached.
    ///
    /// `nil` is a refusal to answer, not an empty chain: a caller deciding
    /// something from what is NOT in the chain must not decide it from a chain
    /// that stopped early. The bound is for a pid recycled into a cycle
    /// mid-walk, which would otherwise spin forever; a real chain is a handful
    /// of links.
    static func commandNames(from pid: pid_t, limit: Int = 64) -> [String]? {
        chain(from: pid, limit: limit, reading: commandName(of:))
    }

    /// What `read` says of each process from `pid` up to the root, `pid`'s
    /// own first — or `nil` when it said nothing of one, or a link could not
    /// be read, before the root was reached (``commandNames(from:limit:)``).
    static func chain<Value>(from pid: pid_t, limit: Int = 64, reading read: (pid_t) -> Value?) -> [Value]? {
        var values: [Value] = []
        var current = pid
        for _ in 0..<limit {
            guard let value = read(current) else { return nil }
            values.append(value)
            // pid 1 (launchd, init, systemd) roots every chain, and a parent of
            // 0 is the root too: the kernel's own, on Linux.
            guard current > 1, let parent = parent(of: current) else {
                return current <= 1 || parentIsRoot(current) ? values : nil
            }
            current = parent
        }
        return nil
    }

    /// Whether `pid`'s recorded parent is 0, which is the root of the tree
    /// rather than an unreadable link.
    private static func parentIsRoot(_ pid: pid_t) -> Bool {
        #if canImport(Darwin)
            return unsafe kernelInfo(of: pid)?.kp_eproc.e_ppid == 0
        #elseif canImport(Glibc) || canImport(Musl)
            return procStat(of: pid)?.parentField == 0
        #else
            return false
        #endif
    }

    #if canImport(Darwin)
        /// The kernel's record of a process, or `nil` if it has exited.
        private static func kernelInfo(of pid: pid_t) -> kinfo_proc? {
            var info = unsafe kinfo_proc()
            var size = unsafe MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            let ok = mib.withUnsafeMutableBufferPointer {
                unsafe sysctl($0.baseAddress, u_int($0.count), &info, &size, nil, 0) == 0
            }
            // A dead pid succeeds with size 0 rather than failing — hence both checks.
            guard ok, size > 0 else { return nil }
            return unsafe info
        }

        /// The short name in a process's kernel record, or `nil` where it is
        /// empty or not UTF-8.
        private static func commandName(in info: kinfo_proc) -> String? {
            var info = unsafe info
            let name = unsafe withUnsafeBytes(of: &info.kp_proc.p_comm) { raw -> String? in
                unsafe String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8)
            }
            return name?.isEmpty == false ? name : nil
        }
    #elseif canImport(Glibc) || canImport(Musl)
        /// The fields of `/proc/<pid>/stat` a walk needs.
        private struct ProcStat {
            var name: String
            var parentField: Int32
            /// `tty_nr`, or `nil` where the line is cut short of it.
            var terminalField: Int32?
            var parent: pid_t? { parentField > 0 ? parentField : nil }
        }

        /// `/proc/<pid>/stat`, read as `pid (comm) state ppid …`.
        ///
        /// The name is parenthesised and may itself hold spaces and
        /// parentheses, so it runs to the LAST `)`; the fields after it are
        /// plain, and the parent is the second of them.
        private static func procStat(of pid: pid_t) -> ProcStat? {
            guard let stat = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8),
                let open = stat.firstIndex(of: "("),
                let close = stat.lastIndex(of: ")"), open < close
            else { return nil }
            let name = String(stat[stat.index(after: open)..<close])
            let fields = stat[stat.index(after: close)...].split(separator: " ")
            guard fields.count >= 2, let parent = Int32(fields[1]) else { return nil }
            // state, ppid, pgrp, session, tty_nr.
            let terminal = fields.count >= 5 ? Int32(fields[4]) : nil
            return ProcStat(name: name, parentField: parent, terminalField: terminal)
        }
    #endif

    #endif
}
