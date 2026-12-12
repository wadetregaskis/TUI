//  🖥️ TUI — A Terminal UI framework for Swift
//  TransitionOnProviderRemovalTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIEffects
@testable import TUIFoundation
@testable import TUITestSupport

/// A transition written on structure that hands its members to the stack: an
/// `if`/`else`, a `Group`, a loop, or a view whose modifier is built as one
/// (`.border()`). The transition is put round each member, as SwiftUI puts a
/// modifier written on a group, so each member leaves its own picture at its
/// own address, and the `nil` the `if` becomes has to find them there. It
/// looked where one plain view would have been, found nothing, and the removal
/// jumped.
enum TransitionedProvider: String, CaseIterable, Sendable {
    /// `X.transition(t)`, no structure at all: the control.
    case plain
    /// `X.border().transition(t)`: `.border()` is an `if`/`else` of its own,
    /// the Example's Animation page's panel.
    case bordered
    /// `(c ? A : B).transition(t)`, an `if`/`else` written as one.
    case conditional
    /// `Group { X }.transition(t)`: a group of one.
    case groupOfOne
    /// `Group { X; Y }.transition(t)`: two members, each leaving.
    case groupOfTwo
    /// `ForEach(…) { … }.transition(t)`: keyed rows, each leaving.
    case loop
    /// `Group { X; Y }.transition(t).onAppear { … }`: behind a wrapper that
    /// draws its content unchanged.
    case groupOfTwoAppearing
}

/// How the slot is held while a removal plays.
enum HeldOrReleased: String, CaseIterable, Sendable {
    case released
    case held

    var space: TransitionSpace { self == .held ? .held : .released }
}

private struct ProviderInIf: View {
    let showing: Bool
    let shape: TransitionedProvider
    let transition: AnyTransition
    let space: TransitionSpace
    /// Read by the conditional shape, so its `if` is a real one.
    let other = true
    /// One view two rows tall, so that held room and room given back tell
    /// apart half-way: the row below a one-row view is on the same row
    /// half-way up as where it stood.
    static let tall = "XXXX\nXXXX"

    @ViewBuilder private var either: some View {
        if other { Text(Self.tall) } else { Text("never") }
    }

    @ViewBuilder private var held: some View {
        switch shape {
        case .plain:
            if showing { Text(Self.tall).transition(transition) }
        case .bordered:
            if showing { Text("XX").border().transition(transition) }
        case .conditional:
            if showing { either.transition(transition) }
        case .groupOfOne:
            if showing { Group { Text(Self.tall) }.transition(transition) }
        case .groupOfTwo:
            if showing {
                Group {
                    Text("XXXX")
                    Text("YYYY")
                }
                .transition(transition)
            }
        case .loop:
            if showing {
                ForEach(["XXXX", "YYYY"], id: \.self) { Text($0) }.transition(transition)
            }
        case .groupOfTwoAppearing:
            if showing {
                Group {
                    Text("XXXX")
                    Text("YYYY")
                }
                .transition(transition)
                .onAppear {}
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            held
            Text("----")
        }
        .transitionSpace(space)
    }
}

@MainActor
@Suite("A transition written on structure that hands its members on plays each member's removal")
struct TransitionOnProviderRemovalTests {

    /// Every shape × held or released: the slot is kept on the frame the view
    /// goes, the picture slides out over the next second, and it has gone at
    /// the end. Held, the row below stands still while it leaves.
    ///
    /// Every frame here is drawn under the animation, so held room given back
    /// at the end glides shut over a second of its own (``gone(_:space:)``).
    @Test("A move plays out where the members were", arguments: TransitionedProvider.allCases, HeldOrReleased.allCases)
    func movePlaysOut(shape: TransitionedProvider, space: HeldOrReleased) {
        let screen = RemovalScreen(animation: .linear(duration: 1)) {
            ProviderInIf(showing: $0, shape: shape, transition: .move(edge: .trailing), space: space.space)
        }
        _ = screen.draw(true, atMillis: 0)
        let shown = screen.draw(true, atMillis: 1100)
        let members = Array(shown.dropLast())
        #expect(shown.last == "----" && !members.isEmpty, "precondition: it arrived: \(shown)")

        #expect(screen.draw(false, atMillis: 1100) == shown, "gone on the frame it was removed")
        let half = screen.draw(false, atMillis: 1600)
        // Half-way out, each member's row slid two cells of its four.
        let slid = members.map { "  " + $0.prefix(2) }
        if space == .held {
            #expect(half == slid + ["----"], "not sliding out half-way, the row below standing still")
        } else {
            // The row below glides up over the members leaving, so only the
            // first is sure to show.
            #expect(half.contains(slid[0]), "not sliding out half-way: \(half)")
        }
        gone(screen, space: space)
    }

    /// A fade, the Example's own: the members are still drawn on the frame
    /// they go and half-way through. (Faded by their colours, which the
    /// stripped rows do not show; a removal that did not play is gone on the
    /// first of these frames.)
    @Test("A fade plays out where the members were", arguments: TransitionedProvider.allCases, HeldOrReleased.allCases)
    func fadePlaysOut(shape: TransitionedProvider, space: HeldOrReleased) {
        let screen = RemovalScreen(animation: .linear(duration: 1)) {
            ProviderInIf(showing: $0, shape: shape, transition: .opacity, space: space.space)
        }
        _ = screen.draw(true, atMillis: 0)
        let shown = screen.draw(true, atMillis: 1100)
        #expect(shown.count > 1, "precondition: it arrived: \(shown)")

        #expect(screen.draw(false, atMillis: 1100) == shown, "gone on the frame it was removed")
        if space == .held {
            #expect(screen.draw(false, atMillis: 1600) == shown, "the row below moved, or the members went")
        } else {
            let half = screen.draw(false, atMillis: 1600)
            #expect(half.contains(shown[0]), "the members went before they faded: \(half)")
        }
        gone(screen, space: space)
    }

    /// After the end the members are not drawn, and once any held room has
    /// glided shut the row below is all there is.
    private func gone<V: View>(_ screen: RemovalScreen<V>, space: HeldOrReleased) {
        let after = screen.draw(false, atMillis: 2200).filter { $0.contains { $0 != " " } }
        #expect(after == ["----"], "still drawn after the end")
        if space == .held {
            #expect(screen.draw(false, atMillis: 3300) == ["----"], "the held room did not close up")
        }
    }

    /// The other half: with nothing animating the change, the members go at
    /// once and the `nil` keeps no slot.
    @Test("With no animation the members go at once", arguments: TransitionedProvider.allCases)
    func unanimatedRemovalSnaps(shape: TransitionedProvider) {
        let screen = RemovalScreen(animation: nil) {
            ProviderInIf(showing: $0, shape: shape, transition: .opacity, space: .released)
        }
        #expect(screen.draw(true, atMillis: 0).count > 1)
        #expect(screen.draw(false, atMillis: 100) == ["----"])
    }
}
