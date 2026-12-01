//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentStampDerivedTests.swift
//
//  A stamp made from what an environment changes against the pass's first:
//  each must say what a stamp built flat from the same environment says.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

private struct NumberKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct TextKey: EnvironmentKey {
    static let defaultValue = ""
}

private struct OtherKey: EnvironmentKey {
    static let defaultValue = 0
}

private final class Service {}

private struct ServiceKey: EnvironmentKey {
    static var defaultValue: Service? { nil }
}

private struct NeutralKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static let defaultValue = 0
}

private struct ClosureKey: EnvironmentKey {
    static var defaultValue: (() -> Void)? { nil }
}

private struct NeutralServiceKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static var defaultValue: Service? { nil }
}

private func environment(_ fill: (inout EnvironmentValues) -> Void) -> EnvironmentValues {
    var values = EnvironmentValues()
    fill(&values)
    return values
}

@MainActor
@Suite("A stamp derived from the pass's first")
struct EnvironmentStampDerivedTests {
    /// Stamps `environments` in order in one pass, the first as the anchor.
    private func pass(_ stamps: EnvironmentStamps, _ environments: [EnvironmentValues]) -> [EnvironmentStamp?] {
        stamps.beginPass()
        let made = environments.map { stamps.stamp(of: $0) }
        stamps.endPass()
        return made
    }

    private let root = environment {
        $0[NumberKey.self] = 1
        $0[TextKey.self] = "root"
    }

    @Test("The same environment two ways round is one stamp, in a pass and across passes")
    func canonical() {
        let stamps = EnvironmentStamps()
        let oneThenTwo = environment {
            $0[NumberKey.self] = 5
            $0[TextKey.self] = "root"
            $0[OtherKey.self] = 2
        }
        let twoThenOne = environment {
            $0[OtherKey.self] = 2
            $0[TextKey.self] = "root"
            $0[NumberKey.self] = 5
        }
        let first = pass(stamps, [root, oneThenTwo, twoThenOne])
        #expect(first[1] === first[2])
        #expect(stamps.counts.derived == 2)
        let second = pass(stamps, [root, twoThenOne])
        #expect(second[0] === first[0])
        #expect(second[1] === first[1])
    }

    @Test("A key set to what the anchor holds is no change, nor is a neutral key")
    func noChange() {
        let stamps = EnvironmentStamps()
        let same = environment {
            $0[NumberKey.self] = 1
            $0[TextKey.self] = String("ro") + "ot"
            $0[NeutralKey.self] = 9
        }
        let made = pass(stamps, [root, same])
        #expect(made[0] === made[1])
    }

    @Test("Each kind of difference, as a flat stamp of the same environment says it")
    func agreesWithFlat() throws {
        let stamps = EnvironmentStamps()
        let service = Service()
        let cases = [
            environment {
                $0[NumberKey.self] = 2
                $0[TextKey.self] = "root"
            },
            environment { $0[NumberKey.self] = 1 },
            environment {
                $0[NumberKey.self] = 1
                $0[TextKey.self] = "root"
                $0[ServiceKey.self] = service
            },
            environment {
                $0[NumberKey.self] = 1
                $0[TextKey.self] = "root"
                $0[ServiceKey.self] = nil
            },
        ]
        let made = pass(stamps, [root] + cases).dropFirst()
        for (index, stamp) in made.enumerated() {
            let derived = try #require(stamp)
            let flat = try #require(stamps.build(cases[index]))
            #expect(derived.base != nil)
            #expect(derived.isEquivalent(to: flat))
            #expect(flat.isEquivalent(to: derived))
            #expect(derived.firstDifference(from: flat) == nil)
            #expect(derived.entries.map(\.key) == flat.entries.map(\.key))
        }
        // And none of them is any other.
        let all = Array(made)
        for left in all.indices {
            for right in all.indices where left != right {
                #expect(all[left]?.isEquivalent(to: all[right]!) == false)
            }
        }
    }

    @Test("An object's identity is a difference, and one that has died equals nothing")
    func objects() throws {
        let stamps = EnvironmentStamps()
        let one = Service()
        let holding = environment { $0[ServiceKey.self] = one }
        let other = environment { $0[ServiceKey.self] = Service() }
        let made = pass(stamps, [environment { $0[NumberKey.self] = 1 }, holding, other, holding])
        #expect(made[1] === made[3])
        #expect(made[1] !== made[2])
    }

    @Test("What cannot be compared has no stamp, on an anchor as flat")
    func uncomparable() {
        let stamps = EnvironmentStamps()
        let withClosure = environment {
            $0[NumberKey.self] = 1
            $0[TextKey.self] = "root"
            $0[ClosureKey.self] = {}
        }
        let made = pass(stamps, [root, withClosure])
        #expect(made[0] != nil)
        #expect(made[1] == nil)
        #expect(stamps.counts.uncomparable == 1)
    }

    @Test("Stamps on different anchors still compare by what they hold")
    func differentAnchors() throws {
        let stamps = EnvironmentStamps()
        let target = environment {
            $0[NumberKey.self] = 7
            $0[TextKey.self] = "root"
        }
        let first = try #require(pass(stamps, [root, target])[1])
        let otherRoot = environment { $0[OtherKey.self] = 3 }
        let second = try #require(pass(stamps, [otherRoot, target])[1])
        #expect(first !== second)
        #expect(first.isEquivalent(to: second))
        #expect(second.isEquivalent(to: first))
    }

    @Test("Equal stamps on different anchors are walked once a pass, however often a record asks (WINDOW-KEY-2)")
    func equalPairWalkedOncePerPass() throws {
        let stamps = EnvironmentStamps()
        let target = environment {
            $0[NumberKey.self] = 7
            $0[TextKey.self] = "root"
        }
        let kept = try #require(pass(stamps, [root, target])[1])
        let otherRoot = environment { $0[OtherKey.self] = 3 }
        let unequal = environment {
            $0[NumberKey.self] = 8
            $0[TextKey.self] = "root"
        }
        for round in 1...2 {
            stamps.beginPass()
            _ = stamps.stamp(of: otherRoot)
            let now = try #require(stamps.stamp(of: target))
            #expect(now !== kept, "a stamp on this pass's anchor")
            // A record per row, each holding the same kept stamp.
            for _ in 0..<5 { #expect(stamps.isEquivalent(now, toKept: kept)) }
            #expect(stamps.counts.equivalentWalks == round, "walked again within the pass")
            let different = try #require(stamps.stamp(of: unequal))
            #expect(!stamps.isEquivalent(different, toKept: kept))
            #expect(stamps.isEquivalent(kept, toKept: kept))
            #expect(stamps.counts.equivalentWalks == round)
            stamps.endPass()
        }
    }

    @Test("A bucket of stamps on one anchor keeps 32, and goes on answering")
    func derivedBucket() {
        let stamps = EnvironmentStamps()
        var held: [EnvironmentStamp?] = []
        stamps.beginPass()
        _ = stamps.stamp(of: root)
        // Unhashed values have a hash of the key alone, so they share a bucket.
        for value in 0..<40 {
            held.append(
                stamps.stamp(
                    of: environment {
                        $0[NumberKey.self] = 1
                        $0[TextKey.self] = "root"
                        $0[UnhashedKey.self] = Unhashed(value: value)
                    }))
        }
        #expect(stamps.counts.overflows == 40 - EnvironmentStamps.bucketCapacity)
        #expect(Set(held.compactMap { $0.map(ObjectIdentifier.init) }).count == 40)
        stamps.endPass()
    }

    @Test("A pass whose first environment holds what the last pass's anchor held starts on that anchor, unbuilt")
    func carried() throws {
        let stamps = EnvironmentStamps()
        let child = environment {
            $0[NumberKey.self] = 5
            $0[TextKey.self] = "root"
        }
        let first = pass(stamps, [root, child])
        // The same values in new storage, a neutral key's set anew, as a frame's
        // root under a new volatile-read tracker is.
        let again = environment {
            $0[TextKey.self] = String("ro") + "ot"
            $0[NumberKey.self] = 1
            $0[NeutralKey.self] = 3
        }
        let second = pass(stamps, [again, child])
        #expect(second[0] === first[0])
        #expect(second[1] === first[1], "what is derived on it is what was derived on it")
        #expect(stamps.counts.carried == 1)
        #expect(stamps.counts.built == 1)
    }

    @Test("A carried anchor is not adopted by an environment that differs, has a key more, or lacks one")
    func carriedOnlyWhenUnchanged() throws {
        let differs = environment {
            $0[NumberKey.self] = 2
            $0[TextKey.self] = "root"
        }
        let more = environment {
            $0[NumberKey.self] = 1
            $0[TextKey.self] = "root"
            $0[OtherKey.self] = 0
        }
        let fewer = environment { $0[NumberKey.self] = 1 }
        for next in [differs, more, fewer] {
            let stamps = EnvironmentStamps()
            let anchor = try #require(pass(stamps, [root])[0])
            let made = try #require(pass(stamps, [next])[0])
            let flat = try #require(stamps.build(next))
            #expect(made !== anchor)
            #expect(made.isEquivalent(to: flat))
            #expect(!made.isEquivalent(to: anchor))
            #expect(stamps.counts.carried == 0)
            // And the pass that did not adopt it anchors on its own first stamp.
            #expect(pass(stamps, [next])[0] === made)
            #expect(stamps.counts.carried == 1)
        }
    }

    @Test("A carried anchor keeps no object alive and nothing a neutral key held")
    func carriedHoldsNothing() throws {
        let stamps = EnvironmentStamps()
        weak var watchedService: Service?
        weak var watchedNeutral: Service?
        do {
            let service = Service()
            let neutral = Service()
            watchedService = service
            watchedNeutral = neutral
            let holding = environment {
                $0[NumberKey.self] = 1
                $0[ServiceKey.self] = service
                $0[NeutralServiceKey.self] = neutral
            }
            _ = pass(stamps, [holding])
        }
        #expect(watchedService == nil, "the carried anchor kept the object alive")
        #expect(watchedNeutral == nil, "the carried anchor kept a neutral key's value alive")
        // Its object has died, so nothing holding a new one is that anchor.
        let replaced = environment {
            $0[NumberKey.self] = 1
            $0[ServiceKey.self] = Service()
        }
        _ = pass(stamps, [replaced])
        #expect(stamps.counts.carried == 0)
    }

    /// The values a carried anchor lets go are noted when the anchor is set,
    /// not found by reading every slot as each pass ends: an anchor adopted
    /// pass after pass, which takes each pass's values into its slots, lets
    /// them go again at each end, and a new anchor lets go of its own.
    @Test("An anchor carried pass after pass lets go of the same values at each end, and a new one of its own")
    func carriedAgainHoldsNothing() throws {
        let stamps = EnvironmentStamps()
        weak var watchedService: Service?
        weak var watchedNeutral: Service?
        weak var watchedOther: Service?
        do {
            let service = Service()
            let neutral = Service()
            watchedService = service
            watchedNeutral = neutral
            let holding = environment {
                $0[NumberKey.self] = 1
                $0[ServiceKey.self] = service
                $0[NeutralServiceKey.self] = neutral
            }
            let first = pass(stamps, [holding])
            for _ in 0..<3 {
                #expect(pass(stamps, [holding])[0] === first[0])
            }
            #expect(stamps.counts.carried == 3)
        }
        #expect(watchedService == nil, "the anchor carried again kept the object alive")
        #expect(watchedNeutral == nil, "the anchor carried again kept a neutral key's value alive")
        // A new anchor, whose neutral key is another: what it lets go is its own.
        do {
            let other = Service()
            watchedOther = other
            let holding = environment {
                $0[TextKey.self] = "other"
                $0[NeutralServiceKey.self] = other
            }
            _ = pass(stamps, [holding])
            _ = pass(stamps, [holding])
            #expect(stamps.counts.carried == 4)
        }
        #expect(watchedOther == nil, "the new anchor kept its neutral key's value alive")
    }

    @Test("An object held under a key is the same anchor while it lives")
    func carriedObject() throws {
        let stamps = EnvironmentStamps()
        let service = Service()
        let holding = environment {
            $0[NumberKey.self] = 1
            $0[ServiceKey.self] = service
        }
        let first = pass(stamps, [holding])
        let second = pass(stamps, [environment {
            $0[ServiceKey.self] = service
            $0[NumberKey.self] = 1
        }])
        #expect(second[0] === first[0])
        #expect(stamps.counts.carried == 1)
    }

    @Test("An emptied cache carries no anchor")
    func resetForgetsCarried() throws {
        let cache = RenderCache()
        let stamps = cache.revalidation.stamps
        let first = pass(stamps, [root])
        cache.reset()
        let second = pass(stamps, [root])
        #expect(second[0] === first[0], "interned all the same")
        #expect(stamps.counts.carried == 0)
    }

    private struct Unhashed: Equatable, Sendable {
        let value: Int
    }

    private struct UnhashedKey: EnvironmentKey {
        static let defaultValue = Unhashed(value: 0)
    }
}
