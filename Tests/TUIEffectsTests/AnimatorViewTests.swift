//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimatorViewTests.swift
//
//  `PhaseAnimator` and `KeyframeAnimator`, and their modifiers (refusal review
//  O2, decisions A37), against what SwiftUI was measured doing
//  (`Tools/SwiftUIProbes/Animation curves, springs and keyframes/p9.out`):
//  a trigger runs through every phase and back to the first, each step
//  animated as the phase it enters says; a trigger-less one cycles, and stops
//  at the first phase after a cycle with nothing animated; keyframes rest at
//  their end and replay from the initial value, part-way from where they were.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIEffects
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// What a page's animator is driven by and what it reported. Observable, so a
/// trigger's change reaches the scene's body, as an app's model would. One per
/// app type, so every app of a type reports into it. (The tests are
/// synchronous from when every headless app shared one `AppState`, and tests
/// that awaited between frames took each other's pending animation
/// completions; each app has its own now — `AppIsolationTests`.)
@Observable
@MainActor
final class AnimatorTestModel {
    var trigger = 0
    var animatedInto: [Int] = []
    var keyframesFrom: [Int] = []
}

private struct PhaseApp: App {
    static let model = AnimatorTestModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            PhaseAnimator([0, 1, 2], trigger: Self.model.trigger) { Text("P\($0)") } animation: { phase in
                Self.model.animatedInto.append(phase)
                return .linear(duration: 0.1)
            }
        }
    }
}

private struct CyclingApp: App {
    static let model = AnimatorTestModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            PhaseAnimator([0, 1, 2]) { Text("P\($0)") } animation: { phase in
                Self.model.animatedInto.append(phase)
                return .linear(duration: 0.1)
            }
        }
    }
}

/// Hunt H-66: a `Text`'s string does not animate, so nothing in a step moves
/// and only the pacing makes it last (H66-PACE (a)).
private struct StillContentApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { PhaseAnimator([0, 1, 2]) { Text("P\($0)") } animation: { _ in .linear(duration: 0.5) } }
    }
}

/// The same phases over content that animates: its opacity moves each step.
private struct FadingContentApp: App {
    static var animation: Animation = .linear(duration: 0.5)
    init() {}
    var body: some Scene {
        WindowGroup {
            PhaseAnimator([0, 1, 2]) { Text("P\($0)").opacity(1 - Double($0) * 0.3) } animation: { _ in Self.animation }
        }
    }
}

private struct UnanimatedApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { PhaseAnimator([0, 1, 2]) { Text("P\($0)") } animation: { _ in nil } }
    }
}

/// The modifier form: the placeholder draws the view the modifier is on.
private struct PhaseModifierApp: App {
    static let model = AnimatorTestModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            Text("X").phaseAnimator([0, 1, 2], trigger: Self.model.trigger) { content, phase in
                HStack(spacing: 0) {
                    Text("P\(phase)")
                    content
                }
            } animation: { _ in .linear(duration: 0.1) }
        }
    }
}

private struct KeyframeApp: App {
    static let model = AnimatorTestModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            KeyframeAnimator(initialValue: 0.0, trigger: Self.model.trigger) { value in
                Text("V\(Int(value.rounded()))")
            } keyframes: { start in
                // In a result builder, where a bare `_ =` is not a statement.
                // swiftlint:disable:next redundant_discardable_let
                let _ = Self.model.keyframesFrom.append(Int(start.rounded()))
                LinearKeyframe(10.0, duration: 0.3)
            }
        }
    }
}

private struct RepeatingApp: App {
    static var repeating = true
    init() {}
    var body: some Scene {
        WindowGroup {
            Text("X").keyframeAnimator(initialValue: 3.0, repeating: Self.repeating) { content, value in
                HStack(spacing: 0) {
                    Text("V\(Int(value.rounded()))")
                    content
                }
            } keyframes: { _ in
                LinearKeyframe(7.0, duration: 0.1)
                LinearKeyframe(10.0, duration: 0.2)
            }
        }
    }
}

/// A second keyframe app, for the interrupted run: its own model.
private struct InterruptedKeyframeApp: App {
    static let model = AnimatorTestModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            KeyframeAnimator(initialValue: 0.0, trigger: Self.model.trigger) { value in
                Text("V\(Int(value.rounded()))")
            } keyframes: { start in
                // In a result builder, where a bare `_ =` is not a statement.
                // swiftlint:disable:next redundant_discardable_let
                let _ = Self.model.keyframesFrom.append(Int(start.rounded()))
                LinearKeyframe(10.0, duration: 0.3)
            }
        }
    }
}

private struct NotRepeatingApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            KeyframeAnimator(initialValue: 3.0, repeating: false) { value in Text("V\(Int(value.rounded()))") } keyframes: { _ in
                LinearKeyframe(7.0, duration: 0.1)
                LinearKeyframe(10.0, duration: 0.2)
            }
        }
    }
}

/// Drives an app a frame at a time on a clock of its own — the monotonic
/// instant and the wall date together.
@MainActor
private final class Driver<A: App> {
    let app: TestApp
    private var nanos: Int64 = 0
    private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init(_ app: A) {
        self.app = TestApp(app, width: 30, height: 6)
    }

    /// The numbers after `prefix` drawn so far, each change once.
    private(set) var seen: [Int] = []
    /// The frame, counted from 1, each of `seen` was first drawn at.
    private(set) var seenAtFrame: [Int] = []
    private var frameCount = 0

    /// The frames between one change drawn and the next.
    var gaps: [Int] { zip(seenAtFrame.dropFirst(), seenAtFrame).map { $0 - $1 } }

    /// The frames after which the app asked for the next one: a state change
    /// waiting to be drawn, or a wake due before the next frame's instant.
    /// The driver draws every frame whether asked or not, so this is what a
    /// running app would have drawn.
    private(set) var framesAsked = 0

    func frames(_ count: Int, prefix: Character) {
        for _ in 0..<count {
            nanos += 16_666_667
            frameCount += 1
            app.frame(atNanos: nanos, date: base.addingTimeInterval(Double(nanos) / 1_000_000_000))
            let wakesSoon = app.headless.nextWake(after: nanos).map { $0 <= nanos + 16_666_667 } ?? false
            if app.headless.takeFrameRequest() || wakesSoon { framesAsked += 1 }
            let screen = app.screen.lines.joined()
            if let match = screen.firstMatch(of: /[PV](\d+)/),
                screen[match.range].first == prefix, let number = Int(match.1), seen.last != number
            {
                seen.append(number)
                seenAtFrame.append(frameCount)
            }
        }
    }
}

@MainActor
@Suite("Phase and keyframe animators")
struct AnimatorViewTests {
    @Test("A trigger runs through every phase and back to the first, each step animated as the phase it enters says")
    func triggerRunsThrough() {
        let model = PhaseApp.model
        let driver = Driver(PhaseApp())
        driver.frames(3, prefix: "P")
        #expect(driver.seen == [0] && model.animatedInto.isEmpty, "at rest at the first phase: \(driver.seen)")
        model.trigger += 1
        driver.frames(60, prefix: "P")
        #expect(driver.seen == [0, 1, 2, 0] as [Int], "\(driver.seen)")
        #expect(model.animatedInto == [1, 2, 0] as [Int], "\(model.animatedInto)")
        model.trigger += 1
        driver.frames(60, prefix: "P")
        #expect(driver.seen == [0, 1, 2, 0, 1, 2, 0], "and again: \(driver.seen)")
    }

    @Test("With no trigger it cycles from the first phase while it is drawn")
    func cycles() {
        let driver = Driver(CyclingApp())
        driver.frames(60, prefix: "P")
        // The first step is taken as the animator appears, before its first
        // frame is written (decisions B-D5G-11): the first phase is the walk
        // the step replaced, and what animates starts from it.
        #expect(Array(driver.seen.prefix(7)) == [1, 2, 0, 1, 2, 0, 1] as [Int], "\(driver.seen)")
        #expect(Array(CyclingApp.model.animatedInto.prefix(4)) == [1, 2, 0, 1] as [Int])
    }

    @Test("A cycle with no step animated stops at the first phase, rather than spinning")
    func unanimatedStops() {
        let driver = Driver(UnanimatedApp())
        driver.frames(40, prefix: "P")
        // The first step is in the first frame written, as `cycles` says.
        #expect(driver.seen == [1, 2, 0] as [Int], "\(driver.seen)")
    }

    @Test("A step whose content does not animate still lasts its animation, rather than one frame (H66-PACE (a))")
    func stillContentIsPaced() {
        let driver = Driver(StillContentApp())
        driver.frames(60, prefix: "P")
        // Before: a step a frame, some sixty changes in a second.
        #expect(driver.seen.count - 1 <= 3, "\(driver.seen.count - 1) changes in 60 frames: \(driver.seen)")
        driver.frames(60, prefix: "P")
        #expect(Array(driver.seen.prefix(4)) == [1, 2, 0, 1] as [Int], "cycling, not stalled: \(driver.seen)")
        // 0.5 s is 30 frames, and the frame after it draws the next step.
        #expect(!driver.gaps.isEmpty && driver.gaps.allSatisfy { (30...32).contains($0) }, "\(driver.gaps)")
    }

    @Test("A step over content that animates is paced by its animation, as before")
    func fadingContentIsPaced() {
        FadingContentApp.animation = .linear(duration: 0.5)
        let linear = Driver(FadingContentApp())
        linear.frames(120, prefix: "P")
        #expect(linear.gaps.count >= 2 && linear.gaps.allSatisfy { (30...32).contains($0) }, "\(linear.gaps)")

        FadingContentApp.animation = .default
        let spring = Driver(FadingContentApp())
        spring.frames(120, prefix: "P")
        // The default spring's pace (`logicalCompletionDuration`), not its settle.
        let pace = Animation.default.logicalCompletionDuration ?? 0
        let frames = Int((pace * 60).rounded(.up))
        #expect(
            spring.gaps.count >= 2 && spring.gaps.allSatisfy { (frames...(frames + 2)).contains($0) },
            "\(spring.gaps), pace \(pace) s")
    }

    @Test("A cycling animator whose content does not animate draws a frame or two a step, not sixty a second")
    func stillContentRestsBetweenSteps() {
        let driver = Driver(StillContentApp())
        driver.frames(120, prefix: "P")
        // Four steps in two seconds, each asking for the frame that finishes it
        // and the one that draws the next. Before: every frame asked for the next.
        #expect(driver.framesAsked <= 12, "\(driver.framesAsked) of 120 frames asked for the next")
    }

    @Test("A one-phase animator rests once it appears, as SwiftUI's does")
    func onePhaseRests() {
        var asked = 0
        let app = TestApp(width: 20, height: 3) {
            PhaseAnimator([0]) { Text("P\($0)") } animation: { _ in
                asked += 1
                return .linear(duration: 0.5)
            }
        }
        app.advance(by: .milliseconds(100))
        #expect(app.screen.contains("P0"), "\(app.screen.lines)")
        let drawn = app.headless.framesDrawn
        app.advance(by: .seconds(10))
        // Before: `index = 0` over 0 still claimed the completion, which fired
        // at the end of every frame and asked for the next.
        #expect(app.headless.framesDrawn - drawn <= 1, "\(app.headless.framesDrawn - drawn) frames at rest")
        #expect(asked == 0, "SwiftUI never asks for the animation of a one-phase animator: asked \(asked)")
    }

    @Test("The modifier's placeholder draws the view it is on, beside the phase")
    func modifierPlaceholder() {
        let model = PhaseModifierApp.model
        let driver = Driver(PhaseModifierApp())
        driver.frames(2, prefix: "P")
        #expect(driver.app.screen.contains("P0X"), "\(driver.app.screen.lines)")
        model.trigger += 1
        driver.frames(40, prefix: "P")
        #expect(driver.seen == [0, 1, 2, 0] as [Int], "\(driver.seen)")
    }

    @Test("Keyframes rest at the initial value, play to the end on a trigger and rest there, and replay from the start")
    func keyframesOnATrigger() {
        let model = KeyframeApp.model
        let driver = Driver(KeyframeApp())
        driver.frames(3, prefix: "V")
        #expect(driver.seen == [0] && model.keyframesFrom.isEmpty, "\(driver.seen)")
        model.trigger += 1
        driver.frames(40, prefix: "V")
        #expect(driver.seen.first == 0 && driver.seen.last == 10, "played to the end: \(driver.seen)")
        #expect(driver.seen == driver.seen.sorted() && driver.seen.count > 4, "rising, frame by frame: \(driver.seen)")
        #expect(model.keyframesFrom == [0] as [Int])
        let played = driver.seen.count
        model.trigger += 1
        driver.frames(40, prefix: "V")
        let replay = Array(driver.seen.dropFirst(played))
        #expect(replay.first.map { $0 < 5 } == true && replay.last == 10, "from the start again: \(replay)")
        #expect(model.keyframesFrom == [0, 0] as [Int], "from the initial value, not the end: \(model.keyframesFrom)")
    }

    @Test("Keyframes played out on a trigger stop the frame clock on a test's clock, with no task left to run")
    func finishedKeyframesStopTheClock() {
        let model = AnimatorTestModel()
        let app = TestApp(width: 20, height: 3) {
            KeyframeAnimator(initialValue: 0.0, trigger: model.trigger) { value in
                Text("V\(Int(value.rounded()))")
            } keyframes: { _ in
                LinearKeyframe(10.0, duration: 0.3)
            }
        }
        app.advance(by: .milliseconds(100))
        model.trigger += 1
        app.advance(by: .seconds(1))
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("V10"), "\(app.screen.lines)")
        let drawn = app.headless.framesDrawn
        app.advance(by: .seconds(10))
        // Before: the clock was stopped by a `Task` the test's clock never
        // ran, and ten seconds drew some six hundred frames of the rest value.
        #expect(app.headless.framesDrawn - drawn <= 1, "\(app.headless.framesDrawn - drawn) frames at rest")
    }

    @Test("A trigger while keyframes play starts them again from the value reached")
    func keyframesInterrupted() {
        let app = InterruptedKeyframeApp.model
        let driver = Driver(InterruptedKeyframeApp())
        driver.frames(2, prefix: "V")
        app.trigger += 1
        driver.frames(8, prefix: "V")
        let reached = driver.seen.last ?? 0
        #expect(reached > 0 && reached < 10, "part-way: \(driver.seen)")
        app.trigger += 1
        driver.frames(40, prefix: "V")
        #expect(app.keyframesFrom.count == 2 && app.keyframesFrom[1] == reached, "\(app.keyframesFrom), reached \(reached)")
        #expect(driver.seen == driver.seen.sorted(), "never back to the start: \(driver.seen)")
    }

    @Test("Repeating keyframes play round and round; not repeating, they draw the start and never play")
    func repeatingOrNot() {
        let driver = Driver(RepeatingApp())
        driver.frames(45, prefix: "V")
        let ends = driver.seen.indices.filter { driver.seen[$0] == 10 }
        #expect(ends.count >= 2, "the end reached more than once: \(driver.seen)")
        #expect(ends.first.map { $0 + 1 < driver.seen.count && driver.seen[$0 + 1] < 10 } == true, "\(driver.seen)")
        #expect(driver.app.screen.contains("X"), "the placeholder draws the view")

        let still = Driver(NotRepeatingApp())
        still.frames(30, prefix: "V")
        #expect(still.seen == [3] as [Int], "\(still.seen)")
    }

    @Test("Growing phases while a step is in flight uses the updated phases without crashing")
    func phasesGrowingMidRunDoesNotCrash() {
        let model = GrowingPhasesApp.model
        let driver = Driver(GrowingPhasesApp())
        driver.frames(2, prefix: "P")
        // Kick off step 0 on the 1-element phase list.
        model.trigger += 1
        driver.frames(1, prefix: "P")
        // Grow phases to 3 elements and fire trigger again while step 0 is still in flight.
        model.phases = [0, 1, 2]
        model.trigger += 1
        driver.frames(60, prefix: "P")
        #expect(driver.seen.contains(1) && driver.seen.contains(2) && driver.seen.last == 0, "\(driver.seen)")
    }

    @Test("Toggling repeating on a mounted KeyframeAnimator starts, stops, and restarts playback")
    func togglingRepeatingStartsAndStops() {
        let model = RepeatingToggleApp.model
        let driver = Driver(RepeatingToggleApp())
        driver.frames(5, prefix: "V")
        #expect(driver.seen == [3] as [Int], "should stay at start while repeating is false: \(driver.seen)")

        model.repeating = true
        driver.frames(20, prefix: "V")
        #expect(driver.seen.contains { $0 > 3 } && driver.seen.contains(10), "should play when turned on: \(driver.seen)")

        model.repeating = false
        driver.frames(5, prefix: "V")
        #expect(driver.app.screen.contains("V3"), "should rest at start when turned off: \(driver.app.screen.lines)")

        let beforeRestart = driver.seen.count
        model.repeating = true
        driver.frames(20, prefix: "V")
        let afterRestart = Array(driver.seen.dropFirst(beforeRestart))
        #expect(afterRestart.contains { $0 > 3 }, "should restart when turned on again: \(afterRestart)")
    }
}

@Observable
@MainActor
private final class GrowingPhasesModel {
    var phases = [0]
    var trigger = 0
}

private struct GrowingPhasesApp: App {
    static let model = GrowingPhasesModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            PhaseAnimator(Self.model.phases, trigger: Self.model.trigger) { phase in
                Text("P\(phase)")
            } animation: { _ in
                .linear(duration: 0.2)
            }
        }
    }
}

@Observable
@MainActor
private final class RepeatingToggleModel {
    var repeating = false
}

private struct RepeatingToggleApp: App {
    static let model = RepeatingToggleModel()
    init() {}
    var body: some Scene {
        WindowGroup {
            KeyframeAnimator(initialValue: 3.0, repeating: Self.model.repeating) { value in
                Text("V\(Int(value.rounded()))")
            } keyframes: { _ in
                LinearKeyframe(10.0, duration: 0.2)
            }
        }
    }
}
