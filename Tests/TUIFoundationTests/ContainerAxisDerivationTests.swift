//  🖥️ TUI — A Terminal UI framework for Swift
//  ContainerAxisDerivationTests.swift
//
//  Siblings that publish the same container relationship from the same
//  parent share the one environment the first of them made, within a pass
//  (`DerivedEnvironments`): what `churn`'s 300 rows each copied the column's
//  whole table for.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A stack's children share the environment that says its axis")
struct ContainerAxisDerivationTests {
    /// A column's context, as its rows are handed it: the vertical axis
    /// published, so that a row's own write differs from what is in force.
    private func column() -> RenderContext {
        makeRenderContext(width: 20, height: 4).publishingContainerAxis(.vertical)
    }

    @Test("Within a pass, two rows of one column share one environment")
    func siblingsShare() throws {
        let parent = column()
        let cache = try #require(parent.renderCache)
        cache.beginRenderPass()
        defer { cache.removeInactive() }
        let first = parent.publishingContainerAxis(.horizontal, passesNoWidthOn: true)
        let second = parent.publishingContainerAxis(.horizontal, passesNoWidthOn: true)
        #expect(first.environment.containerAxis == .horizontal)
        #expect(second.environment.containerAxis == .horizontal)
        #expect(first.environment.storageWord == second.environment.storageWord)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 1)
        // The parent is untouched by its children's write.
        #expect(parent.environment.containerAxis == .vertical)
    }

    @Test("A different write, or a different parent, is a derivation of its own")
    func differentWritesDoNotShare() throws {
        let parent = column()
        let cache = try #require(parent.renderCache)
        cache.beginRenderPass()
        defer { cache.removeInactive() }
        let row = parent.publishingContainerAxis(.horizontal)
        let rowPassingNoWidth = parent.setting(\.offeredNoWidth, to: true).publishingContainerAxis(
            .horizontal, passesNoWidthOn: true)
        #expect(row.environment.offeredNoWidth == false)
        #expect(rowPassingNoWidth.environment.offeredNoWidth == true)
        #expect(row.environment.storageWord != rowPassingNoWidth.environment.storageWord)
        let other = parent.setting(\.truncationMode, to: .head).publishingContainerAxis(.horizontal)
        #expect(other.environment.truncationMode == .head)
        #expect(row.environment.truncationMode == .tail)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 0)
    }

    @Test("Outside a pass nothing is shared, and a pass's end lets go of what it kept")
    func onlyWithinAPass() throws {
        let parent = column()
        let cache = try #require(parent.renderCache)
        let first = parent.publishingContainerAxis(.horizontal)
        let second = parent.publishingContainerAxis(.horizontal)
        #expect(first.environment.storageWord != second.environment.storageWord)
        cache.beginRenderPass()
        _ = parent.publishingContainerAxis(.horizontal)
        cache.removeInactive()
        _ = parent.publishingContainerAxis(.horizontal)
        #expect(cache.revalidation.derivedEnvironments.counts.hits == 0)
    }
}

private extension RenderContext {
    func setting<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, to value: V) -> Self {
        var copy = self
        copy.environment[keyPath: keyPath] = value
        return copy
    }
}
