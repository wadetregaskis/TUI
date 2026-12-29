//  🖥️ TUI — A Terminal UI framework for Swift
//  SectionWrapping.swift
//
//  Whether a view is a `Section` under modifiers, and what the containers
//  that read a section as a section — a list, a menu, a picker, a grid, the
//  section APIs — read through them: one answer for every kind of wrapper,
//  so a modifier on a section is never what stops it being one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The Question

extension View {
    // Measured: Tools/SwiftUIProbes/Modified sections (SECTION-WRAPPERS)/.
    // SECTION-WRAPPERS, 2026-12-06: before this one question, each container asked a protocol a
    // wrapper had to conform to, conditionally on its content, and a wrapper that missed one —
    // .foregroundStyle, .tint and .disabled among some thirty — made the section one plain view.
    /// Whether a view of this type is a section: a `Section`, or one under any
    /// number of modifiers, each of which a section stays a section through.
    ///
    /// SwiftUI keeps a modified section a section in every container that reads
    /// one — `Group(sections:)` counts it, a `List` makes its header, its rows and
    /// its footer rows of its own, a menu sets it off with separators under its
    /// header — and the modifier reaches each of its parts: `.disabled(true)`
    /// disables each of its menu items
    /// (measured). Here a
    /// modifier is one of three kinds of view, and each is looked through:
    ///
    /// - a ``ContentRewrapping`` wrapper — `.foregroundStyle`, `.tint`,
    ///   `.disabled`, `.environment`, `.opacity`, `.onAppear` and nearly every
    ///   other modifier — which a container already puts back round each member
    ///   of a `Group` it is written on; written on a section, it is put back
    ///   round each part, with nothing to conform to;
    /// - a ``ModifiedView`` (`.padding`, `.background`, …) and the section
    ///   modifiers of `TUILists` (`.sectionActions`, `.listSectionSeparator`),
    ///   which say how in a ``SectionWrapping`` conformance;
    /// - the `Section` itself (``SectionPartsProviding``).
    ///
    /// A fact about the type, answered once per type and kept, as
    /// ``View/typeMayBeSection`` is: a menu asks it of every item.
    package static var isSectionType: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.sectionType, for: self) {
            if self is any SectionPartsProviding.Type { return true }
            if let wrapping = self as? any SectionWrapping.Type { return wrapping.wrapsSection }
            guard let wrapper = self as? any ContentRewrapping.Type else { return false }
            return wrapper.rewrapsSection
        }
    }
}

extension SectionWrapping {
    /// ``View/isSectionType`` of what a ``SectionWrapping`` view wraps.
    fileprivate static var wrapsSection: Bool {
        WrappedSection.isSectionType
    }
}

extension ContentRewrapping {
    /// ``View/isSectionType`` of what a ``ContentRewrapping`` wrapper wraps.
    fileprivate static var rewrapsSection: Bool {
        WrappedContent.isSectionType
    }
}

// MARK: - Wrappers That Say How

/// A view a section stays a section through that is no
/// ``ContentRewrapping`` wrapper — ``ModifiedView``, and the section
/// modifiers of `TUILists` — saying what it does to the section's parts, for
/// the containers that take them apart, and to the section a `List` reads.
///
/// Conformed unconditionally: whether the view IS a section is its content's
/// to say (``View/isSectionType``), through wrappers of every kind, which a
/// conformance conditional on its content's could not see past.
@MainActor
package protocol SectionWrapping {
    /// The type of the view it is written on.
    associatedtype WrappedSection: View

    /// The view it is written on, a section when ``View/isSectionType`` says so.
    var wrappedSection: WrappedSection { get }

    /// The parts of the section it is written on, as it hands them on.
    func wrappingParts(_ parts: SectionParts) -> SectionParts

    /// The header and footer a `List` draws for the section it is written on,
    /// `section`.
    func sectionInfo(of section: any SectionRowExtractor, context: RenderContext) -> SectionInfo

    /// The rows a `List` draws for the section it is written on, `section`.
    func sectionContentRows<RowID: Hashable>(
        of section: any SectionRowExtractor, context: RenderContext
    ) -> SectionContentRows<RowID>
}

// MARK: - Reading Through Them

extension SectionParts {
    /// The parts of `view` if it is a section, through every modifier on it — what
    /// a menu, a grid and the section APIs take apart.
    package static func parts<V: View>(ofView view: V) -> SectionParts? {
        guard V.isSectionType else { return nil }
        if let section = view as? SectionPartsProviding { return section.sectionParts }
        if let wrapping = view as? any SectionWrapping { return parts(under: wrapping) }
        if let wrapper = view as? any ContentRewrapping { return parts(rewrappedBy: wrapper) }
        return nil
    }

    /// The parts of the section under `wrapper`, as it hands them on.
    private static func parts<W: SectionWrapping>(under wrapper: W) -> SectionParts? {
        parts(ofView: wrapper.wrappedSection).map { wrapper.wrappingParts($0) }
    }

    /// The parts of the section under `wrapper`, a copy of it round each: an
    /// effect's copies all keyed to the section's one place (``OnceAcrossMembers``),
    /// so `Section { … }.onAppear { … }` runs its action once, as a `Group`'s does.
    private static func parts<W: ContentRewrapping>(rewrappedBy wrapper: W) -> SectionParts? {
        guard let parts = parts(ofView: wrapper.wrappedContent) else { return nil }
        if let effect = wrapper as? any OnceAcrossMembers { return parts.putting(anchoredPutBack(effect)) }
        return parts.putting { part, _ in wrapper.rewrapping(part) }
    }

    /// What puts `effect` back round a part: a copy keyed to the section's place.
    fileprivate static func anchoredPutBack<E: OnceAcrossMembers>(_ effect: E) -> SectionParts.PutBack {
        { part, section in effect.anchoringEffect(at: section).rewrapping(part) }
    }
}

extension View {
    /// This view as the section a `List` reads, if it is one, through every modifier
    /// on it.
    ///
    /// A `Section`, or a wrapper that reads it itself (the environment writes,
    /// which only change the context its parts are drawn in), answers directly; a
    /// ``SectionWrapping`` view says how; any other ``ContentRewrapping`` wrapper
    /// draws the section's parts in the context it lays its content out in, then
    /// draws each, as drawn, back through a copy of itself
    /// (`_RewrappedSectionRows`).
    package var sectionRows: (any SectionRowExtractor)? {
        guard Self.isSectionType else { return nil }
        if let section = self as? SectionRowExtractor { return section }
        if let wrapping = self as? any SectionWrapping { return wrapping.sectionRowsThroughWrapper }
        if let wrapper = self as? any ContentRewrapping { return wrapper.sectionRowsPutBack }
        return nil
    }
}

extension SectionWrapping {
    /// The section under this wrapper, as it hands it on to a `List`.
    fileprivate var sectionRowsThroughWrapper: (any SectionRowExtractor)? {
        wrappedSection.sectionRows.map { _WrappedSectionRows(wrapper: self, section: $0) }
    }
}

extension ContentRewrapping {
    /// The section under this wrapper, each part drawn back through a copy of it.
    fileprivate var sectionRowsPutBack: (any SectionRowExtractor)? {
        wrappedContent.sectionRows.map { _RewrappedSectionRows(wrapper: self, section: $0) }
    }
}

/// The section a `List` reads under a ``SectionWrapping`` view.
@MainActor
private struct _WrappedSectionRows<W: SectionWrapping>: SectionRowExtractor {
    let wrapper: W
    let section: any SectionRowExtractor

    func extractSectionInfo(context: RenderContext) -> SectionInfo {
        wrapper.sectionInfo(of: section, context: context)
    }

    func extractSectionContentRows<RowID: Hashable>(context: RenderContext) -> SectionContentRows<RowID> {
        wrapper.sectionContentRows(of: section, context: context)
    }
}

/// The section a `List` reads under a ``ContentRewrapping`` wrapper: its
/// header, its rows and its footer laid out in the context the wrapper lays
/// its content out in, each then drawn, as drawn, back through a copy of the
/// wrapper — which applies what it does to what it draws (an opacity, an
/// offset, a frame), as ``ModifiedView`` applies its modifier to each — so
/// each is a row of the list, as each is a member of a `Group` the wrapper is
/// written on. Every copy is drawn in the section's context, an effect's keyed
/// to the one place (``OnceAcrossMembers``).
@MainActor
private struct _RewrappedSectionRows<W: ContentRewrapping>: SectionRowExtractor {
    let wrapper: W
    let section: any SectionRowExtractor

    func extractSectionInfo(context: RenderContext) -> SectionInfo {
        let info = section.extractSectionInfo(context: wrapper.membersContext(context))
        return SectionInfo(
            headerBuffer: info.headerBuffer.map { redrawn($0, context: context) },
            footerBuffer: info.footerBuffer.map { redrawn($0, context: context) },
            separator: info.separator,
            headerActions: info.headerActions.map { $0.mapping { redrawn($0, context: context) } },
            spacingBelow: info.spacingBelow)
    }

    func extractSectionContentRows<RowID: Hashable>(context: RenderContext) -> SectionContentRows<RowID> {
        var extracted: SectionContentRows<RowID> = section.extractSectionContentRows(
            context: wrapper.membersContext(context))
        extracted.mapBuffers { redrawn($0, context: context) }
        return extracted
    }

    /// `buffer`, a part of the section as drawn, drawn back through a copy of
    /// the wrapper.
    private func redrawn(_ buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        let drawn = BufferView(buffer: buffer)
        let copy =
            (wrapper as? any OnceAcrossMembers).map { SectionParts.anchoredPutBack($0)(drawn, context) } ?? wrapper.rewrapping(drawn)
        var result = renderToBuffer(copy, context: context)
        if result.overlays.isEmpty && !buffer.overlays.isEmpty { result.overlays = buffer.overlays }
        return result
    }
}
