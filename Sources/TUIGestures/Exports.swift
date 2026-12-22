//  🖥️ TUI — A Terminal UI framework for Swift
//  Exports.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// TUIGestures re-exports the module it is built on, as each module of the
// split re-exports its direct dependencies (Documentation/Historical/Module
// split plan, revision 4, §4), so `import TUIGestures` gives an app gestures.
// Its views and modifiers compiled into TUIFoundation until 2026-12-21, when
// the owner ruled that they be a module an app can leave out (SIZE-1221-1 (a),
// `What TUIFoundation's hello world needs (2026-12).md`). What stays there is
// what the run loop drives in every app: the arena that decides which gesture
// or control has a press, which knows a gesture only as a recognizer it feeds
// (`GestureRecognizing`). Each file imports TUIFoundation itself as well
// (CONTRIBUTING.md, "Crossing a module boundary"). The umbrella, Sources/TUI,
// re-exports this module, and so do TUILists, TUINavigation and
// TUICurveEditors, which are built on it.
@_exported import TUIFoundation
