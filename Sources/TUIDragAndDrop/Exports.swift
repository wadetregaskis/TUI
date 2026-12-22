//  🖥️ TUI — A Terminal UI framework for Swift
//  Exports.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// TUIDragAndDrop re-exports the module it is built on, as each module of the
// split re-exports its direct dependencies (Documentation/Historical/Module
// split plan, revision 4, §4), so `import TUIDragAndDrop` gives an app drag
// and drop. Its modifiers compiled into TUIFoundation until 2026-12-21, when
// the owner ruled that they be a module an app can leave out (SIZE-1221-1 (a),
// `What TUIFoundation's hello world needs (2026-12).md`). What stays there is
// the drag session, which the run loop drives, and what the lists, tables,
// tabs and text fields build their own drags and drops from (`_DragHandle`,
// `DropZone`, `TransferKeys`): functions, which the linker drops from an app
// that calls none. So none of those modules depends on this one, and only the
// umbrella, Sources/TUI, re-exports it.
@_exported import TUIFoundation
