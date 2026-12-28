//  🖥️ TUI — A Terminal UI framework for Swift
//  StyleDerivationTests.swift
//
//  Siblings that publish the same paint from the same parent share the one
//  environment the first of them wrote, within a pass (`DerivedEnvironments`):
//  what each of session/notes' link labels copied its parent's whole table for.
//  The key is the colour's exact bytes, so any colour that differs at all is a
//  derivation of its own.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Style wrappers' siblings share the environment that says their paint")
struct StyleDerivationTests {
    /// What `.foregroundStyle(colour)` publishes to its content, from `context`.
    private func styled(_ colour: Color, from context: RenderContext) -> RenderContext {
        let view = _StyleEnvironmentView(
            content: EmptyView(), style: colour, slot: .foreground, fades: true, clearsLevels: true)
        return view.wrappedContentContext(context) ?? context
    }

    /// A parent with levels set above, which a primary foreground clears.
    private func parent() -> RenderContext {
        var context = makeRenderContext(width: 20, height: 4)
        context.environment.secondaryForegroundStyle = .color(.red)
        context.environment.tertiaryForegroundStyle = .color(.blue)
        return context
    }

    @Test("Within a pass, two siblings of one colour share one environment, with every write made")
    func siblingsShare() throws {
        let parent = parent()
        let cache = try #require(parent.renderCache)
        cache.beginRenderPass()
        defer { cache.removeInactive() }
        let first = styled(.gray, from: parent)
        let second = styled(.gray, from: parent)
        #expect(first.environment.storageWord == second.environment.storageWord)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 1)
        for context in [first, second] {
            #expect(context.environment.foregroundStyle == Color.gray._paint(in: parent.environment))
            #expect(context.environment.secondaryForegroundStyle == nil)
            #expect(context.environment.tertiaryForegroundStyle == nil)
            #expect(context.environment.foregroundStyleIsDefault == false)
            #expect(context.environmentApplicationDepth == parent.environmentApplicationDepth + 1)
        }
        // The parent is untouched by its children's writes.
        #expect(parent.environment.secondaryForegroundStyle == .color(.red))
    }

    @Test("Colours a byte apart — a channel, the alpha, a light/dark pair — are derivations of their own")
    func differentColoursDoNotShare() throws {
        let parent = parent()
        let cache = try #require(parent.renderCache)
        cache.beginRenderPass()
        defer { cache.removeInactive() }
        let pair = try #require(Color.lightDark(light: .rgb(10, 20, 30), dark: .rgb(30, 20, 10)))
        // A pair a byte apart in the half the page draws: a style is published
        // resolved for the scheme, so two pairs alike there ARE one paint.
        let otherPair = try #require(Color.lightDark(light: .rgb(10, 20, 30), dark: .rgb(30, 20, 11)))
        let colours: [Color] = [
            .rgb(10, 20, 30), .rgb(10, 20, 31), .rgb(10, 20, 30).opacity(0.5), .gray, .red, pair, otherPair,
            .palette256(30), .ansi(.red),
        ]
        let contexts = colours.map { styled($0, from: parent) }
        let painted = colours.map { $0._paint(in: parent.environment) }
        for (paint, context) in zip(painted, contexts) {
            #expect(context.environment.foregroundStyle == paint)
        }
        #expect(Set(contexts.map(\.environment.storageWord)).count == colours.count)
        #expect(Set(painted.compactMap(\.solid).map(\.derivationBits)).count == colours.count)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 0)
    }

    @Test("A default ink and a stated one of the same colour are derivations of their own")
    func defaultAndStatedDoNotShare() throws {
        let parent = makeRenderContext(width: 20, height: 4)
        let cache = try #require(parent.renderCache)
        cache.beginRenderPass()
        defer { cache.removeInactive() }
        let stated = styled(.gray, from: parent)
        let byDefault = _StyleEnvironmentView(
            content: EmptyView(), style: Color.gray, slot: .foreground, fades: true, clearsLevels: true,
            keepsStated: true
        ).wrappedContentContext(parent)
        #expect(stated.environment.foregroundStyleIsDefault == false)
        #expect(byDefault?.environment.foregroundStyleIsDefault == true)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 0)
    }

    @Test("Outside a pass nothing is shared")
    func onlyWithinAPass() throws {
        let parent = parent()
        let cache = try #require(parent.renderCache)
        let first = styled(.gray, from: parent)
        let second = styled(.gray, from: parent)
        #expect(first.environment.storageWord != second.environment.storageWord)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 0)
    }
}
