//  🖥️ TUI — A Terminal UI framework for Swift
//  TUIEnvironmentDocsCLI.swift
//
//  Shared marker-block splicing and CLI option parsing for `tui-environment-docs`
//  and `TUIEnvironmentDocsTests`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// An error in command-line options or article marker blocks.
package struct TUIEnvironmentDocsUsageError: Error, Equatable {
    package let message: String

    package init(_ message: String) {
        self.message = message
    }
}

/// Shared `<!-- tui-environment-docs: ... -->` marker parsing and article block
/// rewriting so the CLI tool and documentation tests never drift.
package enum TUIEnvironmentDocsMarkers {
    /// Returns the content range between `<!-- tui-environment-docs: name -->\n`
    /// and the matching `<!-- /tui-environment-docs -->` marker, or `nil`.
    package static func blockRange(named name: String, in page: String) -> Range<String.Index>? {
        let start = "<!-- tui-environment-docs: \(name) -->\n"
        let end = "<!-- /tui-environment-docs -->"
        guard let opening = page.range(of: start),
            let closing = page.range(of: end, range: opening.upperBound..<page.endIndex)
        else { return nil }
        return opening.upperBound..<closing.lowerBound
    }

    /// Rewrites every generated environment-variable block (`end-user`,
    /// `developer`, `detected`, `code`) in `page`.
    package static func replacingArticleBlocks(in page: String, path: String = "<article>") throws -> String {
        var updated = page
        let blocks: [(name: String, text: String)] = [
            ("end-user", TUIEnvironmentVariables.markdownTables(audience: .endUser)),
            ("developer", TUIEnvironmentVariables.markdownTables(audience: .developer)),
            ("detected", TUIEnvironmentVariables.markdownTables(audience: .detected)),
            ("code", TUIEnvironmentVariables.markdownCodeSettings()),
        ]
        for block in blocks {
            guard let range = blockRange(named: block.name, in: updated) else {
                throw TUIEnvironmentDocsUsageError("\(path) has no block \(block.name)")
            }
            updated.replaceSubrange(range, with: block.text)
        }
        return updated
    }
}

/// Parsed command-line options for `tui-environment-docs`.
package struct TUIEnvironmentDocsOptions: Equatable {
    package enum Format: String, Equatable {
        case man, mdoc, markdown
    }

    package var format = Format.man
    package var audience = TUIEnvironmentVariable.Audience.endUser
    package var includesHeading = true
    package var output: String?

    /// Reads `arguments`, or throws what to tell the caller.
    package init(arguments: [String]) throws(TUIEnvironmentDocsUsageError) {
        var remaining = arguments[...]
        while let argument = remaining.popFirst() {
            switch argument {
            case "--format":
                let value = remaining.popFirst() ?? ""
                guard let format = Format(rawValue: value) else {
                    throw TUIEnvironmentDocsUsageError("--format takes man, mdoc or markdown, not \"\(value)\"")
                }
                self.format = format
            case "--audience":
                let value = remaining.popFirst() ?? ""
                guard let audience = Self.audiences[value] else {
                    throw TUIEnvironmentDocsUsageError(
                        "--audience takes end-user, developer or detected, not \"\(value)\"")
                }
                self.audience = audience
            case "--no-heading":
                includesHeading = false
            case "--output":
                guard let path = remaining.popFirst() else {
                    throw TUIEnvironmentDocsUsageError("--output takes a file")
                }
                output = path
            default:
                throw TUIEnvironmentDocsUsageError("unknown option \"\(argument)\"")
            }
        }
    }

    private static let audiences: [String: TUIEnvironmentVariable.Audience] = [
        "end-user": .endUser, "developer": .developer, "detected": .detected,
    ]

    /// The generated documentation text requested by these options.
    package var text: String {
        switch format {
        case .man:
            TUIEnvironmentVariables.manPageSection(format: .man, audience: audience, includesHeading: includesHeading)
        case .mdoc:
            TUIEnvironmentVariables.manPageSection(format: .mdoc, audience: audience, includesHeading: includesHeading)
        case .markdown:
            TUIEnvironmentVariables.markdownSection(audience: audience)
        }
    }
}
