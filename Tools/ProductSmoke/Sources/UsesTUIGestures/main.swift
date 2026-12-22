//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIGestures

let view = Text("Tap me")
    .onTapGesture {}
    .gesture(DragGesture())

print("UsesTUIGestures: \(String(reflecting: type(of: view)))")
