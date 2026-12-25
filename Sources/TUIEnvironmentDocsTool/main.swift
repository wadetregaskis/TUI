//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  `swift run tui-environment-docs`: prints the table of environment variables in the
//  format asked for, or writes it to a file, for a build or release script. Upgrading
//  TUI then updates what it writes. It's built when someone runs it, and at no other time.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIEnvironmentDocs

let usage = """
    Prints the environment variables TUI reads, for an app's documentation.

      --format man|mdoc|markdown             Man page macros, or Markdown. man by default.
      --audience end-user|developer|detected Whose variables. end-user by default.
      --no-heading                           Leaves out a man page's ENVIRONMENT heading.
      --output FILE                          Writes FILE, and any directories it needs, rather than printing.

    """

/// Rewrites the generated tables of TUI's own article (`swift run tui-environment-docs
/// --update-article`, from a checkout), which a test holds to the table. For TUI's
/// developers, so not in the usage above.
func updateArticle(at path: String) throws {
    let page = try String(contentsOfFile: path, encoding: .utf8)
    let updated = try TUIEnvironmentDocsMarkers.replacingArticleBlocks(in: page, path: path)
    try updated.write(toFile: path, atomically: true, encoding: .utf8)
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--update-article" {
    try updateArticle(at: "Sources/TUI/TUI.docc/Articles/EnvironmentVariables.md")
    exit(0)
}
if arguments.contains("--help") || arguments.contains("-h") {
    print(usage, terminator: "")
    exit(0)
}
/// Does what `arguments` ask for.
func run(arguments: [String]) throws {
    let options = try TUIEnvironmentDocsOptions(arguments: arguments)
    guard let output = options.output else {
        print(options.text, terminator: "")
        return
    }
    let file = URL(fileURLWithPath: output)
    try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try options.text.write(to: file, atomically: true, encoding: .utf8)
}

do {
    try run(arguments: arguments)
} catch let error as TUIEnvironmentDocsUsageError {
    FileHandle.standardError.write(Data("error: \(error.message)\n\n\(usage)".utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
