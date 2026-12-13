//  🖥️ TUI — A Terminal UI framework for Swift
//  CommandsBuilder.swift
//
//  The result builder a scene's commands are written in.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// SwiftUI's builder spells out every arity to ten; so does this one, and the
// longest signatures have ten parameters by design.
// swiftlint:disable function_parameter_count

/// The result builder that commands are written in — mirrors SwiftUI's
/// `CommandsBuilder`.
///
/// You rarely name this type yourself; `Scene.commands(content:)`'s `content`
/// parameter is annotated with it, and so is a ``Commands/body-swift.property``.
/// An `if` and an `if`/`else` compose commands, as in SwiftUI; past ten, wrap
/// some in a `Group`.
@MainActor
@resultBuilder
public struct CommandsBuilder {
    /// Takes one command written in the closure as it is.
    public static func buildExpression<Content: Commands>(_ content: Content) -> Content {
        content
    }

    /// Makes no commands, for a closure with nothing in it.
    public static func buildBlock() -> EmptyCommands {
        EmptyCommands()
    }

    /// Passes a closure's only command through as it is.
    ///
    /// Typed as the commands themselves rather than SwiftUI's `some Commands`,
    /// as ``ViewBuilder``'s is, so a primitive's `body: Never` — whose
    /// `fatalError()` this builder transforms like any other body — type-checks.
    public static func buildBlock<Content: Commands>(_ content: Content) -> Content {
        content
    }

    /// Wraps the commands of an `if` that has no `else`: `nil` while its
    /// condition is false.
    public static func buildIf<Content: Commands>(_ content: Content?) -> Content? {
        content
    }

    /// Wraps the commands of an `if`'s first branch, taken when its condition
    /// is true.
    public static func buildEither<TrueContent: Commands, FalseContent: Commands>(
        first: TrueContent
    ) -> _ConditionalContent<TrueContent, FalseContent> {
        .trueContent(first)
    }

    /// Wraps the commands of an `if`'s `else` branch, taken when its condition
    /// is false.
    public static func buildEither<TrueContent: Commands, FalseContent: Commands>(
        second: FalseContent
    ) -> _ConditionalContent<TrueContent, FalseContent> {
        .falseContent(second)
    }

    /// Hides the type of the commands inside an `if #available`, so the
    /// builder's result doesn't name types an older system lacks.
    public static func buildLimitedAvailability(_ content: any Commands) -> some Commands {
        _AnyCommands(content)
    }
}

// MARK: - Blocks of two to ten

extension CommandsBuilder {
    /// Combines two commands.
    public static func buildBlock<C0: Commands, C1: Commands>(
        _ c0: C0, _ c1: C1
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
        }
    }

    /// Combines three commands.
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands>(
        _ c0: C0, _ c1: C1, _ c2: C2
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
        }
    }

    /// Combines four commands.
    public static func buildBlock<C0: Commands, C1: Commands, C2: Commands, C3: Commands>(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
        }
    }

    /// Combines five commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
        }
    }

    /// Combines six commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
            commands.step(5, c5)
        }
    }

    /// Combines seven commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
            commands.step(5, c5)
            commands.step(6, c6)
        }
    }

    /// Combines eight commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands, C7: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
            commands.step(5, c5)
            commands.step(6, c6)
            commands.step(7, c7)
        }
    }

    /// Combines nine commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands,
        C7: Commands, C8: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
            commands.step(5, c5)
            commands.step(6, c6)
            commands.step(7, c7)
            commands.step(8, c8)
        }
    }

    /// Combines ten commands.
    public static func buildBlock<
        C0: Commands, C1: Commands, C2: Commands, C3: Commands, C4: Commands, C5: Commands, C6: Commands,
        C7: Commands, C8: Commands, C9: Commands
    >(
        _ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9
    ) -> some Commands {
        _TupleCommands { commands in
            commands.step(0, c0)
            commands.step(1, c1)
            commands.step(2, c2)
            commands.step(3, c3)
            commands.step(4, c4)
            commands.step(5, c5)
            commands.step(6, c6)
            commands.step(7, c7)
            commands.step(8, c8)
            commands.step(9, c9)
        }
    }
}

// swiftlint:enable function_parameter_count
