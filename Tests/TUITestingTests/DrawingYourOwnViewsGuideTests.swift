//  🖥️ TUI — A Terminal UI framework for Swift
//  DrawingYourOwnViewsGuideTests.swift
//
//  The samples of the "Drawing Your Own Views" article, compiled as an app's
//  code is (no @testable), and the pictures the article shows checked against
//  what they draw. Change a sample here and in the article together.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting

// MARK: - The samples, as the article prints them

/// "Start by Composing": a level meter from text, padding and a border.
private struct Meter: View {
    let label: String
    let level: Int  // 0...10

    var body: some View {
        HStack(spacing: 1) {
            Text(label)
            Text(String(repeating: "█", count: level) + String(repeating: "░", count: 10 - level))
                .foregroundStyle(level > 7 ? .red : .green)
        }
        .padding(.horizontal, 1)
        .border()
    }
}

/// "Shapes and Gradients": a filled shape and an outlined one.
private struct Gauge: View {
    var body: some View {
        VStack {
            Capsule()
                .fill(LinearGradient(colors: [.green, .yellow, .red],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 20, height: 1)
            RoundedRectangle(cornerRadius: 1)
                .stroke(.cyan)
                .frame(width: 12, height: 3)
        }
    }
}

/// "Canvas, for Anything Computed": a sparkline, a pixel a column.
private struct Sparkline: View {
    let samples: [Double]  // each 0...1

    var body: some View {
        Canvas { context, _ in
            let grid = context.pixelGrid
            guard !samples.isEmpty else { return }
            for x in 0..<grid.width {
                let sample = samples[x * samples.count / grid.width]
                let y = Int(((1 - sample) * Double(grid.height - 1)).rounded())
                context.setPixel(x: x, y: y, to: .green)
            }
        }
        .canvasGrain(.braille)
        .frame(width: 8, height: 1)
    }
}

/// "Drawing Cells Yourself": a ruler as wide as it's offered.
private struct Ruler: View, Renderable, Layoutable {
    var body: Never { fatalError("Ruler draws itself") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        .flexibleWidth(minWidth: 1, height: 1)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let color = context.environment.foregroundStyle?.representative
            ?? context.environment.palette.accent
        let ticks = (0..<context.availableWidth).map { $0.isMultiple(of: 5) ? "┼" : "─" }.joined()
        return FrameBuffer(lines: [ticks.styled(foreground: color)])
    }
}

/// "What a Drawn View Leaves to Others": the state, the focus and the keys
/// in a composite view around the drawn one.
private struct Zoom: View {
    @State private var steps = 1

    var body: some View {
        HStack {
            Text("Zoom \(steps)×")
            Ruler()
        }
        .focusable()
        .onKeyPress(.rightArrow) {
            steps = min(steps + 1, 9)
            return .handled
        }
    }
}

// MARK: - Their pictures

@MainActor
@Suite("The Drawing Your Own Views article's samples")
struct DrawingYourOwnViewsGuideTests {
    @Test("A meter composed from text draws its bar inside a border")
    func meter() {
        let app = TestApp(width: 20, height: 3) { Meter(label: "CPU", level: 4) }
        for row in ["╭────────────────╮", "│ CPU ████░░░░░░ │", "╰────────────────╯"] {
            #expect(app.screen.contains(row), "\(app.screen)")
        }
    }

    @Test("A stroked rounded rectangle draws in box-drawing lines, with round corners")
    func gauge() {
        let app = TestApp(width: 20, height: 4) { Gauge() }
        for row in ["╭──────────╮", "│          │", "╰──────────╯"] {
            #expect(app.screen.contains(row), "\(app.screen)")
        }
    }

    @Test("A sparkline draws one braille dot a pixel column")
    func sparkline() {
        let app = TestApp(width: 8, height: 1) {
            Sparkline(samples: [0, 0.3, 0.6, 1, 0.6, 0.3, 0, 0.3, 0.6, 1, 0.6, 0.3, 0, 0.3, 0.6, 1])
        }
        #expect(app.screen.contains("⡠⠊⠢⡠⠊⠢⡠⠊"), "\(app.screen)")
    }

    @Test("A drawn ruler fills the width it is offered")
    func ruler() {
        let app = TestApp(width: 12, height: 1) { Ruler() }
        #expect(app.screen.contains("┼────┼────┼─"), "\(app.screen)")
    }

    @Test("A drawn ruler draws in the foreground style set above it, as the article says")
    func rulerTakesTheForegroundStyle() {
        let orange = TestApp(width: 12, height: 1) { Text("┼").foregroundStyle(.orange) }
            .screen.style(of: "┼")?.foreground
        let styled = TestApp(width: 12, height: 1) { Ruler().foregroundStyle(.orange) }
        let plain = TestApp(width: 12, height: 1) { Ruler() }
        #expect(orange != nil)
        #expect(styled.screen.style(of: "┼")?.foreground == orange)
        #expect(styled.screen.style(of: "─")?.foreground == orange)
        // Without the style the ruler takes the palette's accent, so the
        // check above can't pass by the accent happening to be orange.
        #expect(plain.screen.style(of: "┼")?.foreground != orange)
    }

    @Test("The composite around a drawn view holds its state and takes its keys")
    func zoom() {
        let app = TestApp(width: 20, height: 1) { Zoom() }
        #expect(app.screen.contains("Zoom 1× ┼────┼"), "\(app.screen)")
        _ = app.press(.tab)
        _ = app.press(.right)
        #expect(app.screen.contains("Zoom 2× ┼────┼"), "\(app.screen)")
    }
}
