//  🖥️ TUI — A Terminal UI framework for Swift
//  AssetCatalog+AppKit.swift
//
//  SwiftUI's named colours and images from an asset catalogue Xcode compiled
//  (`Assets.car`), which only AppKit reads. Here, in `TUIAppKit`, rather
//  than in `TUI`: see `Exports.swift` in this module for why.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(AppKit)
    import AppKit
    import TUIBitmaps
    import TUIFoundation

    // Each initializer here is TUI's of the same name with one more place
    // to look. TUI declares its own `@_disfavoredOverload`, so these win in
    // a file that imports this module, and TUI's is the only one elsewhere.
    // Each asks TUI's first — the uncompiled catalogue and plain resource
    // files a SwiftPM build has — and AppKit only for what that does not find,
    // so importing this module never changes what an app already drew.

    extension Color {
        /// Looks up a colour set by name in an asset catalogue — mirrors
        /// SwiftUI's `init(_:bundle:)`.
        ///
        /// As TUI's own `init(_:bundle:)`, which reads the uncompiled
        /// catalogue `swift build` copies into a resource bundle, and then, for
        /// a name that has none, the compiled catalogue (`Assets.car`) an
        /// Xcode build makes, through `NSColor(named:bundle:)`. Its light and
        /// dark colours are kept as TUI's are, and the one drawn is the one
        /// for the colour scheme where it is drawn (see `Color(nsColor:)`);
        /// where they cannot be kept, the one for the colour scheme a view
        /// reads where nothing has set a palette, chosen when it is made.
        ///
        /// - Parameters:
        ///   - name: The colour set's name.
        ///   - bundle: Where to look, or `nil` for the app's main bundle.
        public init(_ name: String, bundle: Bundle? = nil) {
            self = Self.catalogColor(named: name, in: bundle) ?? CompiledCatalog.color(named: name, in: bundle ?? .main) ?? .clear
        }
    }

    extension Image {
        /// Loads an image by name from an asset catalogue — mirrors SwiftUI's
        /// `init(_:bundle:)`.
        ///
        /// As TUI's own `init(_:bundle:)` — an uncompiled catalogue, then a
        /// plain resource file — and then, for a name that has neither, the
        /// compiled catalogue (`Assets.car`) an Xcode build makes, through
        /// `Bundle.image(forResource:)`. Its natural size is the catalogue
        /// image's size in points, as SwiftUI's is.
        ///
        /// - Parameters:
        ///   - name: The image's name in the catalogue.
        ///   - bundle: The bundle to search, or `nil` for the main bundle.
        public init(_ name: String, bundle: Bundle? = nil) {
            self = Image(compiledCatalogNamed: name, bundle: bundle)
        }

        /// Loads an image by name from an asset catalogue, with a label in words
        /// — mirrors SwiftUI's `init(_:bundle:label:)`.
        ///
        /// Found as `init(_:bundle:)` finds it. `label` is accepted for the
        /// accessibility a terminal does not have.
        ///
        /// - Parameters:
        ///   - name: The image's name in the catalogue.
        ///   - bundle: The bundle to search, or `nil` for the main bundle.
        ///   - label: What the image shows, in words.
        public init(_ name: String, bundle: Bundle? = nil, label: Text) {
            self = Image(compiledCatalogNamed: name, bundle: bundle)
        }

        /// Loads an image by name from an asset catalogue, for decoration only —
        /// mirrors SwiftUI's `init(decorative:bundle:)`.
        ///
        /// Found as `init(_:bundle:)` finds it.
        ///
        /// - Parameters:
        ///   - name: The image's name in the catalogue.
        ///   - bundle: The bundle to search, or `nil` for the main bundle.
        public init(decorative name: String, bundle: Bundle? = nil) {
            self = Image(compiledCatalogNamed: name, bundle: bundle)
        }

        /// TUI's lookup, then the compiled catalogue, then the missing
        /// file TUI draws for a name it cannot find.
        private init(compiledCatalogNamed name: String, bundle: Bundle?) {
            if let image = Self.bundleResource(named: name, in: bundle) {
                self = image
            } else if let picture = CompiledCatalog.picture(named: name, in: bundle ?? .main) {
                self.init(decorative: picture.image, scale: picture.scale)
            } else {
                self = Image(.file(name))
            }
        }
    }

    // Decisions B43: an image the app hands over is named by its object's
    // address and drawn out once.
    /// The colours and pictures read out of compiled catalogues, kept for the
    /// process.
    ///
    /// A body that names a catalogue colour or image runs every frame. A
    /// colour is a lookup in the catalogue and a conversion under an
    /// appearance, kept so a frame pays a dictionary read. A picture costs
    /// more: `Bundle.image(forResource:)` makes a new `NSImage` at every call
    /// (measured), and an image the app hands over is named by its object's
    /// address and drawn out once, so without this every frame
    /// would be a new picture, drawn out again. Each is rendered once, under
    /// the appearance TUI chooses variants by, to a `CGImage` that is kept.
    enum CompiledCatalog {
        struct Picture {
            let image: CGImage
            let scale: CGFloat
        }

        private struct Key: Hashable {
            let bundlePath: String
            let name: String
            let isDark: Bool
        }

        /// Process-wide memo of compiled-catalogue pictures. Key: bundle path,
        /// resource name, and dark-mode flag (everything `picture(named:in:)`
        /// reads). Bound: 256 entries (including misses). Dropped: emptied whole
        /// when full.
        private static let pictures = FlushingMemo<Key, Picture?>(limit: 256)

        /// Process-wide memo of compiled-catalogue colours. Key: bundle path,
        /// colour name, and dark-mode flag (everything `color(named:in:)` reads).
        /// Bound: 256 entries (including misses). Dropped: emptied whole when full.
        private static let colors = FlushingMemo<Key, Color?>(limit: 256)

        /// Told of every colour lookup asked of AppKit rather than served from
        /// the memo, while a task binds it: the test seam that verifies a colour
        /// is read once, not every frame (`AssetCatalogTests`).
        @TaskLocal static var colorLookupReporter: TaskLocalReporter<String>?

        /// The colour `name` in `bundle`'s compiled catalogue, or `nil` where
        /// it has none: both its variants, chosen where it is drawn, or where
        /// they cannot be kept, the one for the appearance a catalogue's
        /// variants are chosen by (which is why the key has the scheme in it).
        static func color(named name: String, in bundle: Bundle) -> Color? {
            let key = Key(bundlePath: bundle.bundlePath, name: name, isDark: Color.catalogColorScheme == .dark)
            return colors.value(for: key) {
                colorLookupReporter?(name)
                var color: Color?
                if let named = NSColor(named: name, bundle: bundle) {
                    appearance.performAsCurrentDrawingAppearance { color = Color(nsColor: named) }
                }
                return color
            }
        }

        /// The appearance a catalogue's light and dark variants are chosen
        /// by — TUI's `Color.catalogColorScheme`, in AppKit's terms.
        static var appearance: NSAppearance {
            NSAppearance(named: Color.catalogColorScheme == .dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()
        }

        static func picture(named name: String, in bundle: Bundle) -> Picture? {
            let isDark = Color.catalogColorScheme == .dark
            let key = Key(bundlePath: bundle.bundlePath, name: name, isDark: isDark)
            return pictures.value(for: key) {
                var picture: Picture?
                // The largest representation, as TUI's own reader takes an image
                // set's largest file: a catalogue keeps one per scale.
                if let image = bundle.image(forResource: name), image.size.width > 0,
                    let largest = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide })
                {
                    appearance.performAsCurrentDrawingAppearance {
                        var rect = CGRect(origin: .zero, size: image.size)
                        if let cgImage = unsafe largest.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                            picture = Picture(image: cgImage, scale: CGFloat(cgImage.width) / image.size.width)
                        }
                    }
                }
                return picture
            }
        }
    }
#endif
