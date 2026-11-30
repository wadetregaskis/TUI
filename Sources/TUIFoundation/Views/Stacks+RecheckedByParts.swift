//  🖥️ TUI — A Terminal UI framework for Swift
//  Stacks+RecheckedByParts.swift
//
//  The stacks as parts of a re-checked row (Option C, COMPOSED-ROWS): by what
//  each one's `==` compares, its content by its parts, so a row of `Equatable`
//  views in the framework's wrappers is re-checked though the stack around
//  them is not `Equatable`. Beside the stacks' files rather than in them, which
//  are at their length ceiling; a field added to a stack's `==` joins its
//  comparison here.
//
//  Created by Wade Tregaskis
//  License: MIT

extension HStack: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [Content.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        lhs.alignment == rhs.alignment && lhs.spacing == rhs.spacing
            && lhs.resolvesSpacingPerPair == rhs.resolvesSpacingPerPair && parts(lhs.content, rhs.content)
    }
}

extension VStack: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [Content.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        lhs.alignment == rhs.alignment && lhs.spacing == rhs.spacing && parts(lhs.content, rhs.content)
    }
}

extension ZStack: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [Content.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        lhs.alignment == rhs.alignment && parts(lhs.content, rhs.content)
    }
}
