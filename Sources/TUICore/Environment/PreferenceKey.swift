//  🖥️ TUI — A Terminal UI framework for Swift
//  PreferenceKey.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Preference Key Protocol

/// A key for defining preference values that propagate up the view hierarchy.
///
/// Unlike Environment (which flows top-down), Preferences flow bottom-up
/// from child views to parent views.
///
/// # Example
///
/// ```swift
/// struct NavigationTitleKey: PreferenceKey {
///     static var defaultValue: String = ""
///
///     static func reduce(value: inout String, nextValue: () -> String) {
///         value = nextValue()
///     }
/// }
///
/// extension PreferenceValues {
///     var navigationTitle: String {
///         get { self[NavigationTitleKey.self] }
///         set { self[NavigationTitleKey.self] = newValue }
///     }
/// }
/// ```
public protocol PreferenceKey {
    /// The type of value for this preference.
    associatedtype Value

    /// The default value when no preference is set.
    static var defaultValue: Value { get }

    /// Combines a sequence of values into a single value.
    ///
    /// This is called when multiple children set the same preference.
    /// The default implementation uses the last value.
    ///
    /// - Parameters:
    ///   - value: The current accumulated value.
    ///   - nextValue: A closure that returns the next value to combine.
    static func reduce(value: inout Value, nextValue: () -> Value)
}

extension PreferenceKey {
    /// Combines two values for the same key by keeping the later one.
    ///
    /// The default the protocol's own documentation describes: when several
    /// children set the same preference, the last one up the tree wins. A key
    /// that needs to accumulate instead — summing heights, unioning a set —
    /// overrides this; one that names a single winner (the usual case) does
    /// not have to write anything.
    ///
    /// - Parameters:
    ///   - value: The accumulated value so far, replaced in place.
    ///   - nextValue: Produces the next child's value. Called once.
    public static func reduce(value: inout Value, nextValue: () -> Value) {
        value = nextValue()
    }
}

// MARK: - Preference Values

// Not public. Could be public if a view that draws its own cells is given a way to publish preferences.
/// A collection of preference values propagated up the view hierarchy.
@usableFromInline
package struct PreferenceValues {
    /// One key's value, and the key's own way of combining two of them.
    ///
    /// The fold is carried WITH the value because the only place that knows the
    /// key's type is the subscript that wrote it: ``merge(_:)`` walks
    /// `[ObjectIdentifier: …]` and has no `K` to call ``PreferenceKey/reduce(value:nextValue:)``
    /// through. Without it merge could only assign, which for an accumulating
    /// key means a child scope's value REPLACING everything the parent had
    /// already collected — two nested `.onPreferenceChange` observers over a
    /// summing key reported the inner subtree's total as the whole tree's.
    private struct Entry {
        var value: Any
        /// `reduce(value: &accumulated) { next }`, with both sides erased.
        /// Applied parent-first, which is the order `reduce` is specified in:
        /// `value` is what has been collected so far and `nextValue()` is the
        /// child arriving now.
        ///
        /// In place: what was collected is held only by the value `reduce` is
        /// given, so a key that collects an array adds to it, and doesn't copy
        /// all of it for each child.
        let fold: (_ accumulated: inout Any, _ next: Any) -> Void

        /// Folds `next`, the same key's value in the scope arriving now, in.
        mutating func combine(_ next: Self) {
            next.fold(&value, next.value)
        }
    }

    /// Storage for preference values.
    private var storage: [ObjectIdentifier: Entry] = [:]

    /// Creates empty preference values.
    @usableFromInline
    package init() {}

    /// Accesses the preference value for the given key.
    @usableFromInline
    package subscript<K: PreferenceKey>(key: K.Type) -> K.Value {
        get {
            if let value = storage[ObjectIdentifier(key)]?.value as? K.Value {
                return value
            }
            return K.defaultValue
        }
        set {
            storage[ObjectIdentifier(key)] = Entry(value: newValue) { accumulated, next in
                var value = (accumulated as? K.Value) ?? K.defaultValue
                accumulated = ()  // Not held twice while it's reduced: see `fold`.
                K.reduce(value: &value) { (next as? K.Value) ?? K.defaultValue }
                accumulated = value
            }
        }
    }
}

// MARK: - Public API

extension PreferenceValues {
    /// Whether a value has been set for `key` in this scope — as opposed to the
    /// key's `defaultValue`, which the subscript answers for an absent key.
    func containsValue<K: PreferenceKey>(for key: K.Type) -> Bool {
        storage[ObjectIdentifier(key)] != nil
    }

    /// Takes `key`'s value out of this scope, so that what the scope merges
    /// into its parent says nothing about it — for a view that consumes a
    /// preference its subtree declared, as a navigation stack consumes its
    /// screen's transition (``PreferenceStorage/pop(transforming:)``).
    ///
    /// - Parameter key: The key whose value is taken out.
    /// - Returns: The value the scope held, or the key's `defaultValue` where
    ///   it held none.
    @discardableResult
    package mutating func removeValue<K: PreferenceKey>(for key: K.Type) -> K.Value {
        let value = self[key]
        storage.removeValue(forKey: ObjectIdentifier(key))
        return value
    }

    /// Merges another set of preference values into this one.
    ///
    /// Through each key's own ``PreferenceKey/reduce(value:nextValue:)``, not by assignment: a key
    /// that accumulates — summing heights, unioning a set — must accumulate here
    /// too, and this is the only place a scope's collected values meet its
    /// parent's. The default `reduce` is `value = nextValue()`, so a key that
    /// names a single winner still lets the inner scope win, exactly as before.
    ///
    /// - Parameter other: The other preference values to merge.
    @usableFromInline
    package mutating func merge(_ other: Self) {
        for (key, entry) in other.storage {
            guard storage[key]?.combine(entry) == nil else { continue }
            storage[key] = entry
        }
    }
}

// MARK: - Preference Storage

/// The stack of preference values collected during one render pass.
///
/// There is ONE instance per `TUIContext`, reached by every view through the
/// environment, and it is unsynchronised. It is not `Sendable`, so the compiler
/// keeps it on the render path that made it, which is main-actor isolated.
@usableFromInline package final class PreferenceStorage {
    /// Stack of preference values for nested rendering.
    private var stack: [PreferenceValues] = [PreferenceValues()]

    /// Callbacks registered to receive preference changes.
    private var callbacks: [ObjectIdentifier: [(Any) -> Void]] = [:]

    /// Creates a new preference storage.
    package init() {}

    /// The current preference values.
    package var current: PreferenceValues {
        get { stack.last ?? PreferenceValues() }
        set {
            if stack.isEmpty {
                stack.append(newValue)
            } else {
                stack[stack.count - 1] = newValue
            }
        }
    }
}

// MARK: - Public API

extension PreferenceStorage {
    /// Pushes a new preference context.
    package func push() {
        stack.append(PreferenceValues())
    }

    /// Pops the current preference context and merges into parent.
    package func pop() -> PreferenceValues {
        pop { _ in }
    }

    /// Pops the current preference context, lets `transform` rewrite what it
    /// collected, and merges the result into the parent — what
    /// `transformPreference(_:_:)` does to its subtree's values before its
    /// ancestors see them.
    ///
    /// - Parameter transform: Rewrites the popped values in place.
    /// - Returns: The popped values, as transformed.
    @discardableResult
    package func pop(transforming transform: (inout PreferenceValues) -> Void) -> PreferenceValues {
        guard stack.count > 1 else {
            return stack.last ?? PreferenceValues()
        }

        var popped = stack.removeLast()
        transform(&popped)

        // Merge into parent
        if !stack.isEmpty {
            stack[stack.count - 1].merge(popped)
        }

        return popped
    }

    /// Sets a preference value.
    ///
    /// The scope's first value is taken as it is, and later ones are reduced
    /// into it — never the first into the key's `defaultValue`, which is what
    /// the scope holds only while nothing has set the key. SwiftUI starts from
    /// the first value too: a summing key with a default of 100 and children
    /// setting 1 and 2 reduces to 3, not 103.
    package func setValue<K: PreferenceKey>(_ value: K.Value, forKey key: K.Type) {
        var currentValues = current
        if currentValues.containsValue(for: key) {
            K.reduce(value: &currentValues[key]) { value }
        } else {
            currentValues[key] = value
        }
        current = currentValues

        // Notify callbacks
        let keyId = ObjectIdentifier(key)
        if let keyCallbacks = callbacks[keyId] {
            for callback in keyCallbacks {
                callback(value)
            }
        }
    }

    /// Registers a callback for preference changes.
    package func onPreferenceChange<K: PreferenceKey>(
        _ key: K.Type,
        callback: @escaping (K.Value) -> Void
    ) {
        let keyId = ObjectIdentifier(key)
        let wrappedCallback: (Any) -> Void = { value in
            if let typedValue = value as? K.Value {
                callback(typedValue)
            }
        }

        if callbacks[keyId] == nil {
            callbacks[keyId] = []
        }
        callbacks[keyId]?.append(wrappedCallback)
    }

    /// Prepares preference storage for a new render pass.
    ///
    /// Clears all accumulated callbacks and resets the value stack
    /// to a single empty context. Called at the start of each frame
    /// by `RenderLoop.render()` to prevent callback accumulation.
    package func beginRenderPass() {
        callbacks.removeAll()
        stack = [PreferenceValues()]
    }

    /// Resets all preference state.
    ///
    /// Called once during app shutdown by `TUIContext.reset()`.
    package func reset() {
        stack = [PreferenceValues()]
        callbacks.removeAll()
    }
}
