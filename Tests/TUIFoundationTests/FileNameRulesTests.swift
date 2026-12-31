//  🖥️ TUI — A Terminal UI framework for Swift
//  FileNameRulesTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@Suite("File name rules")
struct FileNameRulesTests {
    @Test("Everywhere: empty, a dot or two, and a slash are no file's name")
    func everywhere() {
        for onWindows in [false, true] {
            for name in ["", ".", "..", "a/b", "/"] {
                #expect(FileNameRules.refuses(name, onWindows: onWindows), "\(name)")
            }
            for name in ["notes", "notes.txt", ".hidden", "a b", "Ünïcödé"] {
                #expect(!FileNameRules.refuses(name, onWindows: onWindows), "\(name)")
            }
        }
    }

    @Test("On Windows: its forbidden characters, a trailing dot or space, and a device's name")
    func windows() {
        for name in [
            "notes:old", #"a\b"#, "a<b", "a>b", #"a"b"#, "a|b", "a?b", "a*b", "tab\there",
            "notes.", "notes ", "CON", "con", "nul.txt", "Com1", "LPT9.log", "CONIN$", "conout$.x",
        ] {
            #expect(FileNameRules.refuses(name, onWindows: true), "\(name)")
            // Each is a file's name everywhere else.
            #expect(!FileNameRules.refuses(name, onWindows: false), "\(name)")
        }
        // Names that only start like a device's are files.
        for name in ["CONSOLE", "nullable.txt", "COM10", "LPT", "AUXILIARY"] {
            #expect(!FileNameRules.refuses(name, onWindows: true), "\(name)")
        }
    }

    @Test("The characters Windows forbids are the ones a settings file's suite loses")
    func forbiddenCharacters() {
        for character in #"<>:"/\|?*"# { #expect(FileNameRules.isForbiddenOnWindows(character)) }
        #expect(FileNameRules.isForbiddenOnWindows("\u{1}"))
        for character in "aZ0 .-_é" { #expect(!FileNameRules.isForbiddenOnWindows(character)) }
    }

    @Test("NUL bytes and forbidden ASCII scalars combined into multi-scalar graphemes are still refused")
    func nulAndMultiScalarGraphemes() {
        let withNul = "foo\u{0}bar"
        let combinedSlash = "a/\u{0301}b"
        let withCRLF = "a\r\nb"
        let combinedBackslash = "a\\\u{0301}b"
        let combinedColon = "notes:\u{0301}old"
        // NUL is invalid on every platform (POSIX and Windows).
        for onWindows in [false, true] {
            #expect(FileNameRules.refuses(withNul, onWindows: onWindows))
            // A slash followed by a combining mark is one Swift Character, not
            // equal to "/", but is still a path separator byte on disk.
            #expect(FileNameRules.refuses(combinedSlash, onWindows: onWindows))
        }
        // CRLF is a single Swift Character whose `asciiValue` is nil, and a
        // backslash or colon with a combining mark is a single Character.
        #expect(FileNameRules.refuses(withCRLF, onWindows: true))
        #expect(FileNameRules.refuses(combinedBackslash, onWindows: true))
        #expect(FileNameRules.refuses(combinedColon, onWindows: true))
        #expect(FileNameRules.isForbiddenOnWindows(Character("\r\n")))
        #expect(FileNameRules.isForbiddenOnWindows(Character("/\u{0301}")))
        #expect(FileNameRules.isForbiddenOnWindows(Character(":\u{0301}")))

        // A combining mark after the dot turns `".\u{0301}"` into one Swift
        // Character not equal to `"."`, yet the byte stream still splits the
        // Windows device stem at byte 0x2E.
        for name in ["CON.\u{0301}", "nul.\u{0301}", "COM1.\u{0301}txt"] {
            #expect(FileNameRules.refuses(name, onWindows: true), "\(name.debugDescription)")
            #expect(!FileNameRules.refuses(name, onWindows: false), "\(name.debugDescription)")
        }
        #expect(!FileNameRules.refuses("notes.\u{0301}", onWindows: true))
    }
}
