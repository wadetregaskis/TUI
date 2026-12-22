//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemProviders.swift
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(UniformTypeIdentifiers)
    import Foundation
    import UniformTypeIdentifiers

    /// The item providers a drag's payload amounts to: an `onDrag` provider as
    /// it is, and the values TUI's own `draggable(_:)` carries that have a
    /// standard representation — a string, a URL — wrapped as SwiftUI wraps
    /// a `Transferable`, so an `onDrop` hears them too.
    package enum ItemProviders {
        package static func of(_ payload: Any?) -> [NSItemProvider] {
            // A selection's values: each one's providers, in order.
            if let selection = payload as? DragItems { return selection.items.flatMap { of($0) } }
            switch payload {
            case let provider as NSItemProvider: return [provider]
            case let providers as [NSItemProvider]: return providers
            case let string as String: return [NSItemProvider(object: string as NSString)]
            case let url as URL: return [NSItemProvider(object: url as NSURL)]
            default: return []
            }
        }

        /// The providers of `payload` with an item conforming to one of `types`.
        package static func of(_ payload: Any?, conformingTo types: [UTType]) -> [NSItemProvider] {
            of(payload).filter { provider in
                types.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
            }
        }
    }

    extension DropInfo {
        /// Whether at least one item the drag carries conforms to one of
        /// `contentTypes` — SwiftUI's `hasItemsConforming(to:)`.
        public func hasItemsConforming(to contentTypes: [UTType]) -> Bool {
            !ItemProviders.of(payload?.value, conformingTo: contentTypes).isEmpty
        }

        /// The item providers the drag carries that conform to one of
        /// `contentTypes` — SwiftUI's `itemProviders(for:)`.
        public func itemProviders(for contentTypes: [UTType]) -> [NSItemProvider] {
            ItemProviders.of(payload?.value, conformingTo: contentTypes)
        }
    }
#endif
