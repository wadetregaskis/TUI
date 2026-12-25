//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentDocsCLITests.swift
//
//  Unit tests for `TUIEnvironmentDocsOptions` and `TUIEnvironmentDocsMarkers`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIEnvironmentDocs

@Suite("Environment docs CLI options and markers")
struct EnvironmentDocsCLITests {
    @Test("Default options produce man-page end-user output with heading")
    func defaultOptions() throws {
        let options = try TUIEnvironmentDocsOptions(arguments: [])
        #expect(options.format == .man)
        #expect(options.audience == .endUser)
        #expect(options.includesHeading)
        #expect(options.output == nil)
        #expect(options.text.hasPrefix(".SH ENVIRONMENT\n"))
    }

    @Test("Parses --format, --audience, --no-heading, and --output flags")
    func parsesAllFlags() throws {
        let options = try TUIEnvironmentDocsOptions(arguments: [
            "--format", "mdoc", "--audience", "developer", "--no-heading", "--output", "/tmp/env.1",
        ])
        #expect(options.format == .mdoc)
        #expect(options.audience == .developer)
        #expect(!options.includesHeading)
        #expect(options.output == "/tmp/env.1")
        #expect(!options.text.contains(".Sh ENVIRONMENT"))
        #expect(options.text.contains("TUI_RECORD_SNAPSHOTS"))

        let markdown = try TUIEnvironmentDocsOptions(arguments: ["--format", "markdown", "--audience", "detected"])
        #expect(markdown.format == .markdown)
        #expect(markdown.audience == .detected)
        #expect(markdown.text.contains("TERM_PROGRAM"))
    }

    @Test("Invalid options throw descriptive usage errors")
    func rejectsInvalidOptions() {
        #expect(throws: TUIEnvironmentDocsUsageError("--format takes man, mdoc or markdown, not \"html\"")) {
            _ = try TUIEnvironmentDocsOptions(arguments: ["--format", "html"])
        }
        #expect(throws: TUIEnvironmentDocsUsageError("--audience takes end-user, developer or detected, not \"all\"")) {
            _ = try TUIEnvironmentDocsOptions(arguments: ["--audience", "all"])
        }
        #expect(throws: TUIEnvironmentDocsUsageError("--output takes a file")) {
            _ = try TUIEnvironmentDocsOptions(arguments: ["--output"])
        }
        #expect(throws: TUIEnvironmentDocsUsageError("unknown option \"--bogus\"")) {
            _ = try TUIEnvironmentDocsOptions(arguments: ["--bogus"])
        }
    }

    @Test("replacingArticleBlocks rewrites all four marker blocks and rejects missing blocks")
    func replacesArticleBlocks() throws {
        let template = """
            # Intro
            <!-- tui-environment-docs: end-user -->
            stale
            <!-- /tui-environment-docs -->
            <!-- tui-environment-docs: developer -->
            stale
            <!-- /tui-environment-docs -->
            <!-- tui-environment-docs: detected -->
            stale
            <!-- /tui-environment-docs -->
            <!-- tui-environment-docs: code -->
            stale
            <!-- /tui-environment-docs -->
            """
        let updated = try TUIEnvironmentDocsMarkers.replacingArticleBlocks(in: template, path: "test.md")
        #expect(!updated.contains("stale"))
        #expect(updated.contains("NO_COLOR"))
        #expect(updated.contains("TUI_RECORD_SNAPSHOTS"))
        #expect(updated.contains("TERM_PROGRAM"))

        #expect(throws: TUIEnvironmentDocsUsageError("missing.md has no block end-user")) {
            _ = try TUIEnvironmentDocsMarkers.replacingArticleBlocks(in: "# empty", path: "missing.md")
        }
    }
}
