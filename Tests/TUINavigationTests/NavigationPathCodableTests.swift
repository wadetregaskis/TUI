//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationPathCodableTests.swift
//
//  Saving and restoring a navigation path: `codable`, its representation's
//  `Codable` conformance, and `init(_:)` back from it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// Internal, not private: a value is restored by its type's name, and a
/// private type's name carries a per-file discriminator the lookup cannot
/// resolve (see `NavigationPath.CodableRepresentation`).
struct PathCodableRecipe: Codable, Hashable {
    let name: String
}

enum PathCodableIngredient: String, Codable, Hashable {
    case flour, water
}

/// Hashable but not Codable: a path holding one cannot be saved.
private struct Ephemeral: Hashable {
    let id: Int
}

@Suite("NavigationPath saving and restoring")
struct NavigationPathCodableTests {

    private func roundTrip(_ path: NavigationPath) throws -> NavigationPath {
        let codable = try #require(path.codable)
        let data = try JSONEncoder().encode(codable)
        let decoded = try JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: data)
        return NavigationPath(decoded)
    }

    @Test("A path of Codable values of several types restores to itself")
    func mixedTypesRoundTrip() throws {
        var path = NavigationPath()
        path.append(PathCodableRecipe(name: "bread"))
        path.append(PathCodableIngredient.flour)
        path.append(42)
        let restored = try roundTrip(path)
        #expect(restored == path)
        #expect(restored.elements.map { $0.base is PathCodableRecipe } == [true, false, false] as [Bool])
    }

    @Test("An empty path restores to an empty path")
    func emptyRoundTrip() throws {
        #expect(try roundTrip(NavigationPath()).isEmpty)
    }

    @Test("A path holding a value that is not Codable has no representation")
    func nonCodableHasNone() {
        var path = NavigationPath([PathCodableRecipe(name: "bread")])
        #expect(path.codable != nil)
        path.append(Ephemeral(id: 1))
        #expect(path.codable == nil)
    }

    @Test("Equal paths have equal representations")
    func representationsCompare() {
        let first = NavigationPath([PathCodableRecipe(name: "a"), PathCodableRecipe(name: "b")])
        let second = NavigationPath([PathCodableRecipe(name: "a"), PathCodableRecipe(name: "b")])
        let other = NavigationPath([PathCodableRecipe(name: "a")])
        #expect(first.codable == second.codable)
        #expect(first.codable != other.codable)
    }

    @Test("Equal paths holding dictionaries have equal deterministic representations")
    func dictionaryRepresentationsCompare() {
        // Build two distinct Dictionary instances with identical contents;
        // without sortedKeys, JSONEncoder emits keys in each Dictionary's
        // randomised hash order so equal paths produce unequal representations.
        var dictA: [String: Int] = [:]
        var dictB: [String: Int] = [:]
        for i in 0..<8 { dictA["k\(i)"] = i }
        for i in (0..<8).reversed() { dictB["k\(i)"] = i }
        #expect(dictA == dictB)
        let first = NavigationPath([dictA])
        let second = NavigationPath([dictB])
        #expect(first == second)
        #expect(first.codable == second.codable)
    }

    @Test("A saved path names the module that declares each value's type")
    func representationNamesTheDeclaringModule() throws {
        // Why a type that moves between modules stops decoding from a path
        // saved before the move (documented on `codable`). A path holding
        // `LocalizationService.Language` names TUIStrings since step B2
        // carved it out; it named TUIFoundation after step B1 and TUI
        // before, and a path saved under either no longer decodes.
        let path = NavigationPath([LocalizationService.Language.german])
        let data = try JSONEncoder().encode(try #require(path.codable))
        let saved = try #require(String(bytes: data, encoding: .utf8))
        #expect(saved.contains("TUIStrings"), "\(saved)")
        #expect(!saved.contains("TUIFoundation"), "\(saved)")
        #expect(try roundTrip(path) == path)
    }

    @Test("A saved path holding NavigationSplitViewVisibility names TUINavigation")
    func representationNamesTheNavigationModule() throws {
        // The one public `Codable` type of the two directories step B5 carved
        // into TUINavigation (decisions SPB5, "What an app can see"). A path
        // holding it named TUIFoundation between steps B1 and B5, and one
        // saved then no longer decodes.
        let path = NavigationPath([NavigationSplitViewVisibility.detailOnly])
        let data = try JSONEncoder().encode(try #require(path.codable))
        let saved = try #require(String(bytes: data, encoding: .utf8))
        #expect(saved.contains("TUINavigation"), "\(saved)")
        #expect(!saved.contains("TUIFoundation"), "\(saved)")
        #expect(try roundTrip(path) == path)
    }

    @Test("A Codable element whose encode throws emits a diagnostic and returns nil")
    func encodeFailureEmitsDiagnostic() throws {
        struct Metric: Codable, Hashable {
            let value: Double
        }
        let logURL = TestFiles.folder
            .appendingPathComponent("nav-diag-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: logURL) }

        let path = NavigationPath([Metric(value: .nan)])
        #expect(path.codableRepresentation(diagnosticsDestination: logURL.path) == nil)
        let log = try String(contentsOf: logURL, encoding: .utf8)
        #expect(log.contains("NavigationPath"), "expected diagnostic log, got: \(log)")
    }

    @Test("A type name this process does not know fails to decode, rather than dropping a screen")
    func unknownTypeThrows() throws {
        let data = Data(#"["NoSuchModule.NoSuchType", "{}"]"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: data)
        }
    }
}
