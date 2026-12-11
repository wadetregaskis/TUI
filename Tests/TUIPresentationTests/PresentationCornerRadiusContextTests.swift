//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationCornerRadiusContextTests.swift
//
//  Verifies _PresentationCornerRadiusView conforms to DrawsContentUnchanged
//  and forwards its RenderContext.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUIStrings
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("PresentationCornerRadius wrapper forwarding")
struct PresentationCornerRadiusContextTests {
    @Test("_PresentationCornerRadiusView conforms to DrawsContentUnchanged and forwards context")
    func presentationCornerRadiusDrawsContentUnchanged() {
        let wrapped: any View = _PresentationCornerRadiusView(content: Text("hello"), cornerRadius: 0)
        #expect(wrapped is any DrawsContentUnchanged)
        let context = makeRenderContext(width: 20, height: 4)
        let forwarded = (wrapped as? any SingleContentWrapper)?.wrappedContentContext(context)
        #expect(forwarded != nil)
    }
}
