//  🖥️ TUI — A Terminal UI framework for Swift
//  View+Events.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

// MARK: - Key Events

extension View {
    /// Adds a handler for the terminal's key events.
    ///
    /// The handler is called when any key is pressed while this view
    /// is in the view hierarchy, wherever the focus is. Return `true` to
    /// consume the event, or `false` to let it propagate to other handlers.
    ///
    /// TUI-specific: it sees the terminal's own ``KeyEvent``, including the
    /// function keys and bracketed paste, and it is not gated on focus, so
    /// a page can bind a key whatever holds the focus.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text("Press any key")
    ///     .onKeyEvent { event in
    ///         if event.key == .enter {
    ///             doSomething()
    ///             return true  // Consumed
    ///         }
    ///         return false  // Let others handle it
    ///     }
    /// ```
    ///
    /// - Parameter handler: The handler to call on key press. Returns true if handled.
    /// - Returns: A view that handles key presses.
    nonisolated public func onKeyEvent(_ handler: @escaping (KeyEvent) -> Bool) -> some View {
        KeyEventModifier(content: self, keys: nil, handler: handler)
    }

    /// Adds a handler for specific key press events.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text("Use arrow keys")
    ///     .onKeyEvent(keys: [.up, .down]) { event in
    ///         if event.key == .up {
    ///             moveUp()
    ///         } else {
    ///             moveDown()
    ///         }
    ///         return true
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - keys: The keys to listen for.
    ///   - handler: The handler to call on key press. Returns true if handled.
    /// - Returns: A view that handles specific key presses.
    nonisolated public func onKeyEvent(keys: Set<Key>, handler: @escaping (KeyEvent) -> Bool) -> some View {
        KeyEventModifier(content: self, keys: keys, handler: handler)
    }

    /// Adds a handler for a single key press.
    ///
    /// This handler always consumes the event when the specified key is pressed.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text("Press Enter to continue")
    ///     .onKeyEvent(.enter) {
    ///         continueAction()
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key to listen for.
    ///   - action: The action to perform.
    /// - Returns: A view that handles the specific key press.
    nonisolated public func onKeyEvent(_ key: Key, action: @escaping () -> Void) -> some View {
        KeyEventModifier(
            content: self,
            keys: [key],
            handler: { _ in
                action()
                return true
            }
        )
    }
}

// MARK: - Mouse

extension View {
    /// Adds a handler for raw mouse events landing on this view.
    ///
    /// The handler is called with the event in screen coordinates
    /// (relative to the terminal viewport) whenever a mouse event
    /// lands inside this view's rendered bounds. Return `true` to
    /// claim the event — for a `.pressed` event that also captures
    /// the subsequent drag, so the modifier keeps receiving
    /// `.dragged` and `.released` events for the same button even if
    /// the cursor wanders off-view.
    ///
    /// The pointer coming into the view, moving over it and leaving it
    /// (`.entered`, `.moved`, `.exited`) reaches the handler as it reaches
    /// ``View/onHover(perform:)``: beside the views inside this one, which
    /// keep their own hover, a `help(_:)` and an `onContinuousHover` among
    /// them, whatever the handler returns. Like `onHover`, it asks the
    /// terminal to report the pointer's moves while the view is on screen.
    ///
    /// ```swift
    /// Text("Drag me")
    ///     .onMouseEvent { event in
    ///         switch event.phase {
    ///         case .pressed: pressed = true
    ///         case .released: pressed = false
    ///         default: break
    ///         }
    ///         return true
    ///     }
    /// ```
    ///
    /// A terminal reports which cell the pointer is in. Some can say where in
    /// the cell too (Ghostty and iTerm2 among them): pass `subCellLocations:
    /// true` to ask, and read `MouseEvent/preciseX` and `MouseEvent/preciseY`.
    /// The request adds to the app's ``MouseSupport`` while the view is on
    /// screen, rather than replacing it as ``View/mouseSupport(_:)`` would. A
    /// terminal that can't say goes on reporting whole cells. While a terminal
    /// says, a held button's moves within a cell reach the handler that took
    /// the press as `.dragged`, as moves with no button down reach it as
    /// `.moved`.
    ///
    /// ```swift
    /// Canvas { context, size in draw(in: context) }
    ///     .onMouseEvent(subCellLocations: true) { event in
    ///         aim(at: event.preciseX, event.preciseY)
    ///         return true
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - subCellLocations: Whether to ask the terminal where in its cell the
    ///     pointer is. Defaults to `false`.
    ///   - handler: The handler. Returns `true` if consumed.
    /// - Returns: A view that handles mouse events landing on it.
    nonisolated public func onMouseEvent(
        subCellLocations: Bool = false, _ handler: @escaping (MouseEvent) -> Bool
    ) -> some View {
        OnMouseEventModifier(content: self, asksForSubCellLocations: subCellLocations, handler: handler)
    }

    /// Runs `action` when the view is clicked `count` times in quick
    /// succession: `count: 2` for a double-click.
    ///
    /// The ``TapGesture`` it attaches with ``gesture(_:including:)``, and so
    /// ranked as that is: a gesture inside the view, or the view's own press if
    /// it is a control, comes first — a `Button`'s click runs the button, not
    /// this (measured on macOS 15.8). A tap is recognized on the release, which
    /// has to land on the view; see ``TapGesture`` for how far the pointer may
    /// stray, how long a press may last, and how quickly a multi-tap's clicks
    /// must follow one another.
    ///
    /// ```swift
    /// Text(folder.name)
    ///     .onTapGesture(count: 2) { open(folder) }
    ///     .onTapGesture { select(folder) }
    /// ```
    ///
    /// Written as above, a double-click opens and does not select: the single
    /// tap waits until the double tap has failed, as on macOS.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes to run `action`.
    ///     Defaults to `1`.
    ///   - action: The action to perform.
    /// - Returns: The view, with the tap gesture attached.
    @inlinable
    nonisolated public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
        gesture(TapGesture(count: count).onEnded { action() })
    }

    // Internal by the owner's ruling of 2026-10-12: no deprecated SwiftUI API.
    /// The tap with its space given as a ``CoordinateSpace`` value — the form
    /// SwiftUI deprecated for the protocol one, internal here: what the
    /// public form attaches by.
    nonisolated func onTapGesture(
        count: Int = 1, coordinateSpace: CoordinateSpace = .local,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        gesture(SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) })
    }

    // Cells as the location's unit: §2.2 of
    // `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
    /// Runs `action` when the view is clicked `count` times in quick
    /// succession, and tells it where the click landed.
    ///
    /// ```swift
    /// Grid { … }
    ///     .onTapGesture { location in
    ///         let cell = CellPoint(location)
    ///         select(column: cell.x, row: cell.y)
    ///     }
    /// ```
    ///
    /// The ``SpatialTapGesture`` it attaches with ``gesture(_:including:)``: the
    /// location is the click's release, a `CGPoint` as SwiftUI's is, measured in
    /// cells. On a ``Canvas`` the local one is in the canvas's units, so the
    /// canvas can draw at it as it is.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes to run `action`.
    ///     Defaults to `1`.
    ///   - coordinateSpace: Where the location is measured from: the view's
    ///     own top-left cell (`.local`, the default) or the terminal's
    ///     (`.global`).
    ///   - action: The action to perform, given the location.
    /// - Returns: The view, with the tap gesture attached.
    nonisolated public func onTapGesture(
        count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        onTapGesture(count: count, coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }

    /// Adds an action that fires on a scroll wheel tick inside this
    /// view's bounds.
    ///
    /// `delta` is `+1` for upward / leftward scrolls and `-1` for
    /// downward / rightward, matching the sign convention scroll
    /// widgets (Lists, Tables) already use.
    ///
    /// - Parameter action: The action to run on each tick. The
    ///   `direction` argument tells you whether the wheel was scrolled
    ///   `.up` (toward content moving down) or `.down` (toward
    ///   content moving up), or sideways via `.left` / `.right`.
    /// - Returns: A view that consumes scroll events landing on it.
    nonisolated public func onScrollGesture(
        _ action: @escaping (_ direction: ScrollDirection) -> Void
    ) -> some View {
        onScrollWheel { direction in
            action(direction)
            return true
        }
    }

    /// Adds an action that fires on a scroll wheel tick inside this view's
    /// bounds, and says whether it took the tick: ``onScrollGesture(_:)``, able
    /// to decline.
    ///
    /// Return `true` to consume the tick, or `false` to decline it: a declined
    /// tick goes on at once to whatever is under the pointer behind this view,
    /// usually the nearest enclosing ``ScrollView`` or `List`, which scrolls as
    /// though this view weren't there. That scroller keeps its own pause at its
    /// edges before it passes ticks further out (``View/scrollChainingDelay(_:)``).
    ///
    /// The use is a pane of your own that scrolls something itself and gives
    /// way at its ends, so the page around it carries on:
    ///
    /// ```swift
    /// LogPane(lines: lines, top: top)
    ///     .onScrollWheel { direction in
    ///         switch direction {
    ///         case .up where top > 0: top -= 1
    ///         case .down where top < lines.count - height: top += 1
    ///         default: return false  // at an end: the page scrolls
    ///         }
    ///         return true
    ///     }
    /// ```
    ///
    /// TUI-specific, as `onScrollGesture(_:)` is. A name of its own rather than
    /// an overload of that: two overloads differing only in what the closure
    /// returns made every existing closure of several statements ambiguous.
    ///
    /// - Parameter action: The action to run on each tick, given its
    ///   direction. Returns `true` if it handled the tick.
    /// - Returns: A view that offers scroll events landing on it to `action`.
    nonisolated public func onScrollWheel(
        _ action: @escaping (_ direction: ScrollDirection) -> Bool
    ) -> some View {
        // The wheel alone: no request for the pointer's moves, which
        // `onMouseEvent` makes.
        OnMouseEventModifier(content: self, asksForMotion: false) { event in
            guard event.phase == .scrolled else { return false }
            switch event.button {
            case .scrollUp: return action(.up)
            case .scrollDown: return action(.down)
            case .scrollLeft: return action(.left)
            case .scrollRight: return action(.right)
            default: return false
            }
        }
    }
}

/// Direction of a scroll-wheel tick reported to `onScrollGesture(_:)`.
public enum ScrollDirection: Sendable, Equatable {
    case up
    case down
    case left
    case right
}

// MARK: - Value Change

extension View {
    /// Runs `action` whenever `value` turns out different from what it was
    /// on the last frame.
    ///
    /// The action is handed the value before and after the change. Reach for
    /// it to check what someone typed, or to start work a change calls for.
    /// It runs once the walk of the frame is done, before the frame is
    /// written, and state it writes is drawn in the same frame.
    ///
    /// # Example
    ///
    /// ```swift
    /// struct ContentView: View {
    ///     @State var selection = 0
    ///
    ///     var body: some View {
    ///         List(selection: $selection) { ... }
    ///             .onChange(of: selection) { oldValue, newValue in
    ///                 loadDetails(for: newValue)
    ///             }
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - value: The value to observe for changes.
    ///   - initial: Whether to call the action on the first render pass.
    ///     When `true`, the action fires immediately with `oldValue == newValue`.
    ///     Defaults to `false`.
    ///   - action: The action to perform when the value changes, receiving
    ///     the old and new values.
    /// - Returns: A view that triggers an action on value changes.
    nonisolated public func onChange<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (V, V) -> Void
    ) -> some View {
        OnChangeModifier(content: self, value: value, initial: initial, action: action)
    }

    /// Runs `action` whenever `value` turns out different from what it was
    /// on the last frame, without handing it either value.
    ///
    /// Use it when the change itself is all that matters.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text("Count: \(count)")
    ///     .onChange(of: count) {
    ///         playSound()
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - value: The value to observe for changes.
    ///   - initial: Whether to call the action on the first render pass.
    ///     Defaults to `false`.
    ///   - action: The action to perform when the value changes.
    /// - Returns: A view that triggers an action on value changes.
    nonisolated public func onChange<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        OnChangeModifier(content: self, value: value, initial: initial) { _, _ in action() }
    }
}

// MARK: - Lifecycle

extension View {
    /// Executes an action when this view first appears.
    ///
    /// The action is only executed once per view appearance. If the view
    /// is removed and then added again, the action will execute again.
    ///
    /// As in SwiftUI, the action runs before the first frame showing the
    /// view is written, and what it writes is in that frame: it runs once
    /// the walk of the frame is done, and the frame is walked again for what
    /// it changed.
    ///
    /// # Example
    ///
    /// ```swift
    /// struct ContentView: View {
    ///     var body: some View {
    ///         Text("Hello")
    ///             .onAppear {
    ///                 loadData()
    ///             }
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter action: The action to execute, or `nil` for none, which
    ///   lets a caller decide at run time whether there is one.
    /// - Returns: A view that executes the action on appearance.
    nonisolated public func onAppear(perform action: (() -> Void)? = nil) -> some View {
        OnAppearModifier(
            content: self,
            action: action ?? {}
        )
    }

    /// Executes an action when this view disappears.
    ///
    /// The action is executed when the view is no longer rendered.
    ///
    /// # Example
    ///
    /// ```swift
    /// struct ContentView: View {
    ///     var body: some View {
    ///         Text("Hello")
    ///             .onDisappear {
    ///                 cleanup()
    ///             }
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter action: The action to execute, or `nil` for none, which
    ///   lets a caller decide at run time whether there is one.
    /// - Returns: A view that executes the action on disappearance.
    nonisolated public func onDisappear(perform action: (() -> Void)? = nil) -> some View {
        OnDisappearModifier(
            content: self,
            action: action ?? {}
        )
    }

    /// Starts an async task when this view appears.
    ///
    /// The task is automatically cancelled when the view disappears.
    ///
    /// The action **inherits the isolation of the context it is written in**,
    /// as SwiftUI's does. Written inside a view body — which is `@MainActor` —
    /// it runs on the main actor, so reading and writing `@State` in it is
    /// safe and needs no `await`.
    ///
    /// That is the default, not a rule: the parameter carries whatever
    /// isolation the closure actually has, so an action that should not occupy
    /// the main actor says so and runs elsewhere.
    ///
    /// ```swift
    /// .task { model.rows = await load() }        // main actor (the default)
    /// .task { @concurrent in await reindex() }   // off the main actor
    /// .task(myGlobalActorFunction)               // wherever that is isolated
    /// ```
    ///
    /// The remaining option is unchanged from SwiftUI: keep the action on the
    /// main actor and `await` something `@concurrent` (or an actor's method)
    /// from inside it, publishing the result on return.
    ///
    /// # Example
    ///
    /// ```swift
    /// struct ContentView: View {
    ///     var body: some View {
    ///         Text("Loading...")
    ///             .task {
    ///                 await fetchData()
    ///             }
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - priority: The task priority (default: .userInitiated).
    ///   - action: The async action to execute.
    /// - Returns: A view that starts the task on appearance.
    nonisolated public func task(
        priority: TaskPriority = .userInitiated,
        @_inheritActorContext _ action: sending @escaping @isolated(any) @Sendable () async -> Void
    ) -> some View {
        TaskModifier(
            content: self,
            task: action,
            priority: priority,
            id: nil
        )
    }

    /// Starts an async task tied to an identifier, restarting it when the
    /// identifier changes.
    ///
    /// The task starts when the view appears, is cancelled when it disappears,
    /// and — unlike ``task(priority:_:)`` — is cancelled and **restarted**
    /// whenever `id` changes. Mirrors SwiftUI's `task(id:priority:_:)`; use it to
    /// re-run async work when an input changes (a search query, a selected row)
    /// without hand-rolling `onChange` + cancellation.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text(results)
    ///     .task(id: query) {
    ///         results = await search(query)
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - id: A value whose change restarts the task.
    ///   - priority: The task priority (default: .userInitiated).
    ///   - action: The async action to execute.
    /// - Returns: A view that (re)starts the task when `id` changes.
    nonisolated public func task<ID: Equatable>(
        id: ID,
        priority: TaskPriority = .userInitiated,
        @_inheritActorContext _ action: sending @escaping @isolated(any) @Sendable () async -> Void
    ) -> some View {
        TaskModifier(
            content: self,
            task: action,
            priority: priority,
            id: AnyEquatableBox(id)
        )
    }
}

// MARK: - Focus Sections

extension View {
    /// Declares this view as a focus section.
    ///
    /// A focus section is a named, focusable area of the UI. Interactive children
    /// (buttons, menus) within this section are grouped together. Users cycle
    /// between sections with Tab/Shift+Tab.
    ///
    /// Focus sections are **declarative** — they are registered during rendering,
    /// not added/removed imperatively. The `FocusManager` tracks which section
    /// is active and routes focus events accordingly.
    ///
    /// # Example
    ///
    /// ```swift
    /// HStack {
    ///     PlaylistView()
    ///         .focusSection("playlist")
    ///         .statusBarItems {
    ///             StatusBarItem(shortcut: Shortcut.enter, label: "play")
    ///         }
    ///
    ///     TrackListView()
    ///         .focusSection("tracklist")
    ///         .statusBarItems {
    ///             StatusBarItem(shortcut: Shortcut.enter, label: "select")
    ///         }
    /// }
    /// ```
    ///
    /// - Parameter id: A unique identifier for this section. Omit it to derive
    ///   one from the view's identity path, which is what SwiftUI's
    ///   parameterless `focusSection()` compiles to; name it when something
    ///   else has to refer to the section, such as
    ///   ``FocusManager/isActiveSection(_:)``.
    /// - Returns: A view that registers a focus section during rendering.
    nonisolated public func focusSection(_ id: String? = nil) -> some View {
        FocusSectionModifier(content: self, declaredSectionID: id)
    }
}
