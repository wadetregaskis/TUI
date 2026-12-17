//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetDetentGlideClampTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

import TUIPresentation
import TUITesting

@MainActor
@Observable
private final class DetentGlideModel {
    var presented = true
    var detent: PresentationDetent = .height(22)
}

@MainActor
@Suite("Sheet detent glide height is clamped to the available overlay height")
struct SheetDetentGlideClampTests {

    @Test("Shrinking the terminal mid-glide clamps the sheet within the smaller viewport")
    func detentGlideClampsWhenViewportShrinks() {
        let model = DetentGlideModel()
        let app = TestApp(width: 50, height: 30) {
            VStack {
                Text(verbatim: "Backdrop")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sheet(isPresented: Binding(get: { model.presented }, set: { model.presented = $0 })) {
                Dialog(title: "SHEET-HEADER") {
                    Button("Shrink") {
                        withAnimation(.linear(duration: 1)) {
                            model.detent = .height(6)
                        }
                    }
                } footer: {
                    Text(verbatim: "SHEET-FOOTER")
                }
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.height(22), .height(6)], selection: Binding(get: { model.detent }, set: { model.detent = $0 }))
            }
        }

        #expect(app.screen.contains("SHEET-HEADER"))
        #expect(app.screen.contains("SHEET-FOOTER"))
        app.press(.enter)
        // Advance 100ms so the glide is mid-flight around ~20 rows tall.
        app.advance(by: .milliseconds(100))
        // Now shrink the viewport to 10 rows tall (shorter than the mid-glide height).
        app.resize(width: 50, height: 10)
        #expect(app.screen.lines.count == 10)
        #expect(app.screen.contains("SHEET-HEADER"), "mid-glide sheet lost header in 10-row viewport:\n\(app.screen)")
        #expect(app.screen.contains("SHEET-FOOTER"), "mid-glide sheet footer was sliced off in 10-row viewport:\n\(app.screen)")
        #expect(app.screen.contains("╰"), "mid-glide sheet bottom border was sliced off in 10-row viewport:\n\(app.screen)")
    }
}
