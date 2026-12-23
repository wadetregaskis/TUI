//  🖥️ TUI — A Terminal UI framework for Swift
//  HostileInputTests.swift
//
//  Numbers no app means to give, and no terminal means to send, each of which
//  ended the app: a curve's huge coordinate, a negative safe-area padding, a
//  mouse report from past every screen, a mark no picture has, an infinite
//  date. See HostileNumbersSupport.swift.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

#if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
    /// Each in a child process, where a trap is the test's recorded failure and
    /// not the end of the run.
    @Suite("Hostile numbers: one of each kind that ended the app")
    struct HostileInputTests {
        @Test("A curve of any finite size strokes and fills")
        func curves() async {
            await #expect(processExitsWith: .success) { await MainActor.run { HostileInput.curves() } }
        }

        @Test("A safe-area padding of any length draws around a scroll view's bars")
        func scrollBarMargins() async {
            await #expect(processExitsWith: .success) { await MainActor.run { HostileInput.scrollBarMargins() } }
        }

        @Test("A line spacing set in the environment, and one beside a huge reserved limit, draw")
        func lineSpacing() async {
            await #expect(processExitsWith: .success) { await MainActor.run { HostileInput.lineSpacing() } }
        }

        @Test("A mouse report's coordinate is held within a sane reach")
        func mouseReport() async {
            await #expect(processExitsWith: .success) { HostileInput.mouseReport() }
        }

        @Test("A picture mark no picture could have is not read as one")
        func pictureMark() async {
            await #expect(processExitsWith: .success) { HostileInput.pictureMark() }
        }

        @Test("A time source with an infinite date, or none, reads and draws")
        func timeSources() async {
            await #expect(processExitsWith: .success) { await MainActor.run { HostileInput.timeSources() } }
        }

        @Test("A reference to an infinite date, or none, reads")
        func dateReference() async {
            await #expect(processExitsWith: .success) { HostileInput.dateReference() }
        }
    }

    private enum HostileInput {
        @MainActor
        static func curves() {
            for size in [1e30, 1e38, 1e40, 1e100, 1e153, 1e160, .greatestFiniteMagnitude, .infinity, .nan] as [CGFloat] {
                var path = Path()
                path.move(to: .zero)
                path.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: 1, y: 1))
                path.addCurve(
                    to: .zero, control1: CGPoint(x: 1, y: -size), control2: CGPoint(x: size, y: size))
                let curve = path
                drawHostile(
                    Canvas { context, _ in
                        context.stroke(curve, with: .color(.red))
                        context.fill(curve, with: .color(.red))
                    })
                drawHostile(curve.stroke(.red))
            }
        }

        @MainActor
        static func scrollBarMargins() {
            func page(_ length: Int) -> some View {
                ScrollView([.horizontal, .vertical]) {
                    VStack { ForEach(0..<30, id: \.self) { Text(String(repeating: "wide \($0) ", count: 20)) } }
                }
                .scrollIndicators(.visible)
                .scrollIndicatorPlacement(.besideContent)
                .safeAreaPadding(length)
            }
            for length in Hostile.ints { drawHostile(page(length)) }
            // A negative margin is none.
            let lines = [0, -1, -5].map { InputChainHarness(width: 30, height: 8).frame(page($0)).lines }
            precondition(lines[1] == lines[0] && lines[2] == lines[0], "a negative margin moved the bars")
        }

        @MainActor
        static func lineSpacing() {
            let text = Text("one two three four five six seven eight nine ten")
            for count in Hostile.ints {
                drawHostile(text.environment(\.lineSpacing, count))
                drawHostile(text.frame(height: 4).environment(\.lineSpacing, count))
                drawHostile(text.lineLimit(count, reservesSpace: true).lineSpacing(1))
                if count >= 0 { drawHostile(text.lineLimit(count...).lineSpacing(1)) }
            }
        }

        static func mouseReport() {
            let huge = MouseEvent.parseSGR(Array("\u{1B}[<32;9223372036854775807;9223372036854775807M".utf8))
            // Past any window, and room to subtract an origin or add a scroll.
            precondition(huge?.x == 1 << 20 && huge?.y == 1 << 20, "\(String(describing: huge))")
            let near = MouseEvent.parseSGR(Array("\u{1B}[<32;5000;70000M".utf8))
            precondition(near?.x == 4999 && near?.y == 69_999)
        }

        static func pictureMark() {
            let huge = Int.max
            for mark in ["0:1:\(huge):0:1:1", "0:1:0:0:\(huge):1", "0:1:0:\(huge):1:1", "0:1:0:0:1:\(huge)"] {
                for text in ["ab", "界界"] {
                    let line = "\u{1B}[7745:\(mark)m\(text)\u{1B}[0m"
                    precondition(PictureUnderTextMarker.extracting(line).runs.isEmpty, mark)
                }
            }
            let real = PictureUnderTextMarker.sequence(.init(image: 7, x: 4_000, y: 3_000, width: 16, height: 34)) + "a"
            precondition(PictureUnderTextMarker.extracting(real).runs.count == 1)
        }

        static let instants: [Double] = [.infinity, -.infinity, .nan, .greatestFiniteMagnitude, -1e300, 1e18, 0]

        @MainActor
        static func timeSources() {
            for value in instants {
                let date = Date(timeIntervalSinceReferenceDate: value)
                drawHostile(Text(.durationOffset(to: date), format: .time(pattern: .minuteSecond)))
                drawHostile(Text(.durationOffset(to: date), format: .units(allowed: [.hours, .minutes])))
                _ = TimeDataSource<Range<Date>>.dateRange(endingAt: date).read(Date())
                _ = TimeDataSource<Range<Date>>.dateRange(startingAt: date).read(Date())
            }
        }

        static func dateReference() {
            let now = Date()
            for value in instants {
                let date = Date(timeIntervalSinceReferenceDate: value)
                for (point, reference) in [(now, date), (date, now), (date, date)] {
                    let style = SystemFormatStyle.DateReference(to: reference)
                    _ = style.format(point)
                    let (after, before) = (style.discreteInput(after: point), style.discreteInput(before: point))
                    if !point.timeIntervalSinceReferenceDate.isFinite {
                        precondition(after == nil && before == nil, "\(value) changes")
                    }
                }
            }
        }
    }
#endif
