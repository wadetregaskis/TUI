//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIDragAndDrop

let view = Text("Drag me")
    .draggable("carried")
    .dropDestination(for: String.self) { _, _ in true }

print("UsesTUIDragAndDrop: \(String(reflecting: type(of: view)))")
