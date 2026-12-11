//  🖥️ TUI — A Terminal UI framework for Swift
//  FilePanelRemoteNoticeASCIITests.swift
//
//  Verifies FilePanelRemoteNotice draws '!' under ASCII textSpelling even
//  when emoji chrome is enabled.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFilePanels
@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

@MainActor
@Suite("FilePanelRemoteNotice ASCII textSpelling")
struct FilePanelRemoteNoticeASCIITests {
    @Test("FilePanelRemoteNotice draws '!' instead of ':warning:' when textSpelling is ASCII even with emoji chrome")
    func remoteNoticeUsesExclamationForASCIISpelling() {
        var env = EnvironmentValues()
        env.supportsEmojiChrome = true
        env.textSpelling = .ascii(.standard)
        env.focusManager = FocusManager()
        let ctx = RenderContext(availableWidth: 90, availableHeight: 4, environment: env, tuiContext: TUIContext())
        let rendered = renderToBuffer(FilePanelRemoteNotice(hostName: "box"), context: ctx)
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(rendered.contains("! "), "expected ASCII '!', got: \(rendered)")
        #expect(!rendered.contains(":warning:"), "emoji spelling leaked into ASCII notice: \(rendered)")
    }
}
