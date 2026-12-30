//  🖥️ TUI — A Terminal UI framework for Swift
//  GradientNaNAndSpanTests.swift
//
//  Verifies Gradient.ordered establishes a total order past NaN stops and
//  scales wide finite spans without overflowing to infinity.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

@MainActor
@Suite("Gradient NaN stop ordering and wide-span interpolation")
struct GradientNaNAndSpanTests {
    @Test("Gradient.ordered sorts out-of-order finite stops even when NaN stops are present")
    func gradientOrdersPastNaNStopsAndExtremeSpans() {
        let stops: [Gradient.Stop] = [
            .init(color: .rgb(255, 0, 0), location: 0.8),
            .init(color: .rgb(0, 0, 255), location: .nan),
            .init(color: .rgb(0, 255, 0), location: 0.2),
        ]
        let ordered = Gradient(stops: stops).ordered
        #expect(ordered.count == 3)
        #expect(ordered[0].location == 0.2)
        #expect(ordered[1].location == 0.8)
        #expect(ordered[2].location.isNaN)

        // >20 stops with NaN must never trap stdlib TimSort on strict weak ordering.
        var manyStops = (0..<24).map { idx in
            Gradient.Stop(color: .rgb(200, 100, 50), location: Double(23 - idx) / 24.0)
        }
        manyStops.insert(.init(color: .rgb(10, 20, 30), location: .nan), at: 10)
        _ = Gradient(stops: manyStops).color(at: 0.5)

        // Extreme finite span (`-greatestFiniteMagnitude...greatestFiniteMagnitude`) interpolates midpoint cleanly.
        let extreme = Gradient(stops: [
            .init(color: .rgb(0, 0, 0), location: -Double.greatestFiniteMagnitude),
            .init(color: .rgb(255, 255, 255), location: Double.greatestFiniteMagnitude),
        ])
        let mid = extreme.color(at: 0)
        let rgb = mid.rgbComponents
        #expect(rgb != nil)
        if let rgb {
            #expect(rgb.red > 50 && rgb.red < 220, "expected mid-grey, got \(rgb)")
        }
    }

    @Test("Gradient.color(at:) ignores NaN-location stops instead of returning the NaN stop's color")
    func gradientColorIgnoresNaNLocationStops() {
        let gradient = Gradient(stops: [
            .init(color: .rgb(255, 0, 0), location: 0.0),
            .init(color: .rgb(0, 255, 0), location: 1.0),
            .init(color: .rgb(0, 0, 255), location: .nan),
        ])
        #expect(gradient.color(at: 0.0) == .rgb(255, 0, 0))
        #expect(gradient.color(at: 1.0) == .rgb(0, 255, 0))
        let mid = gradient.color(at: 0.5).rgbComponents
        #expect(mid != nil)
        if let mid {
            #expect(mid.red > 100 && mid.green > 100 && mid.blue == 0, "expected red-green midpoint, got \(mid)")
        }

        // Single finite stop + NaN stop holds the finite stop's color everywhere.
        let singleFinite = Gradient(stops: [
            .init(color: .rgb(200, 100, 50), location: 0.4),
            .init(color: .rgb(0, 0, 255), location: .nan),
        ])
        #expect(singleFinite.color(at: 0.0) == .rgb(200, 100, 50))
        #expect(singleFinite.color(at: 0.8) == .rgb(200, 100, 50))
    }
}
