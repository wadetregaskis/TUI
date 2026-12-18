//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueComparisonTests.swift
//
//  What a comparison made from a type says of two values: each rule in
//  `ValueComparison`'s list, and what it refuses for the walk it shares with the
//  value hash.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Comparing two values from their type alone")
struct ValueComparisonTests {
    private let plans = ValueHashPlans()

    private func same<T>(_ left: T, _ right: T, strict: Bool = false) -> Bool? {
        plans.comparison(for: T.self)?.equal(left, right, strict: strict, plans: plans)
    }

    private final class Object {}

    private struct Plain: Equatable {
        var number = 1
    }

    /// Not `Equatable`, so it goes by its fields, with padding between them.
    private struct Padded {
        var byte: UInt8 = 1
        var word = 2
    }

    @Test("`@State`, `@Environment`, `@FocusState` and `@Namespace` are skipped")
    func boundFields() {
        struct Holder {
            @State var state = 1
            @Environment(\.isEnabled) var enabled
            @FocusState var focus: Bool
            @Namespace var space
            var number: Int
        }
        #expect(same(Holder(number: 1), Holder(number: 1)) == true)
        #expect(same(Holder(state: 2, number: 1), Holder(state: 3, number: 1)) == true)
        #expect(same(Holder(number: 1), Holder(number: 2)) == false)
    }

    @Test("A field's own `==` decides, and an array or string compares by value")
    func equatables() {
        struct Holder {
            var list: [Int]
            var text: String
            var plain: Plain
        }
        let text = String(repeating: "long enough to be on the heap ", count: 4)
        #expect(same(Holder(list: [1, 2], text: text, plain: Plain()), Holder(list: [1, 2], text: text + "", plain: Plain())) == true)
        #expect(same(Holder(list: [1, 2], text: "", plain: Plain()), Holder(list: [1, 3], text: "", plain: Plain())) == false)
        #expect(same(Holder(list: [], text: "a", plain: Plain()), Holder(list: [], text: "b", plain: Plain())) == false)
    }

    @Test("A type's own `==` is its whole answer, whatever else it holds")
    func ownEquality() {
        struct Ignoring: Equatable {
            var key: Int
            var action: () -> Void
            static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
        }
        #expect(same(Ignoring(key: 1) {}, Ignoring(key: 1) {}, strict: true) == true)
        #expect(same(Ignoring(key: 1) {}, Ignoring(key: 2) {}) == false)
    }

    /// Plain data whose `==` reads fewer fields than its value holds.
    private struct ByID: Equatable {
        var id: Int
        var name: Int
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    /// The same, with padding after `flag`: its bytes are not all defined.
    private struct PaddedByID: Equatable {
        var flag: UInt8
        var id: Int
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    @Test("Plain data every byte of which is defined compares by its bytes, not its `==` (O-26)")
    func plainDataByBytes() {
        #expect(same(0.0, -0.0) == false)
        #expect(same(Double.nan, .nan) == true)
        #expect(same(ByID(id: 1, name: 1), ByID(id: 1, name: 2)) == false)
        #expect(same(ByID(id: 1, name: 1), ByID(id: 1, name: 1)) == true)
        struct Holder {
            var value: Double
            var item: ByID
            var maybe: Double?
        }
        #expect(same(Holder(value: 0, item: ByID(id: 1, name: 1), maybe: 0), Holder(value: -0.0, item: ByID(id: 1, name: 1), maybe: 0)) == false)
        #expect(same(Holder(value: .nan, item: ByID(id: 1, name: 1), maybe: .nan), Holder(value: .nan, item: ByID(id: 1, name: 1), maybe: .nan)) == true)
        #expect(same(Holder(value: 1, item: ByID(id: 1, name: 1), maybe: 0), Holder(value: 1, item: ByID(id: 1, name: 1), maybe: -0.0)) == false)
    }

    @Test("Where a byte may be undefined, or the type is not plain data, its `==` still decides")
    func notPlainDataByEquality() {
        // Padding: never read, so the type's `==` answers.
        #expect(same(PaddedByID(flag: 1, id: 1), PaddedByID(flag: 2, id: 1)) == true)
        struct Named: Equatable {
            var id: Int
            var name: String
            static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        }
        #expect(same(Named(id: 1, name: "a"), Named(id: 1, name: "b")) == true)
        #expect(same(Named(id: 1, name: "a"), Named(id: 2, name: "a")) == false)
    }

    @Test("A closure and a `Binding` are ignored, unless strict, where they are changed")
    func opaque() {
        struct Closure {
            var number: Int
            var action: () -> Int
        }
        #expect(same(Closure(number: 1) { 1 }, Closure(number: 1) { 2 }) == true)
        #expect(same(Closure(number: 1) { 1 }, Closure(number: 2) { 1 }) == false)
        #expect(same(Closure(number: 1) { 1 }, Closure(number: 1) { 1 }, strict: true) == false)

        struct Bound {
            var binding: Binding<Int>
        }
        let binding = Binding.constant(1)
        #expect(same(Bound(binding: binding), Bound(binding: binding)) == true)
        #expect(same(Bound(binding: binding), Bound(binding: binding), strict: true) == false)
    }

    @Test("An optional compares its case, then its payload by its own comparison")
    func optionals() {
        struct Holder {
            var action: (() -> Void)?
        }
        #expect(same(Holder(action: nil), Holder(action: nil), strict: true) == true)
        #expect(same(Holder(action: nil), Holder {}) == false)
        #expect(same(Holder {}, Holder {}) == true)
        #expect(same(Holder {}, Holder {}, strict: true) == false)
    }

    @Test("A conditional compares its branch, then that branch's content")
    func conditionals() {
        typealias Branch = ConditionalView<Text, EmptyView>
        #expect(same(Branch.trueContent(Text("a")), Branch.trueContent(Text("a"))) == true)
        #expect(same(Branch.trueContent(Text("a")), Branch.trueContent(Text("b"))) == false)
        #expect(same(Branch.trueContent(Text("a")), Branch.falseContent(EmptyView())) == false)
    }

    @Test("A class compares by identity")
    func classes() {
        struct Holder {
            var object: Object
        }
        let object = Object()
        #expect(same(Holder(object: object), Holder(object: object)) == true)
        #expect(same(Holder(object: object), Holder(object: Object())) == false)
    }

    @Test("Bytes between fields are not read: padding says nothing")
    func padding() {
        var left = Padded()
        var right = Padded()
        // A value laid over memory whose padding byte differs.
        withUnsafeMutableBytes(of: &left) { unsafe $0[1] = 0xAA }
        withUnsafeMutableBytes(of: &right) { unsafe $0[1] = 0x55 }
        #expect(plans.comparison(for: Padded.self)?.equal(left, right, strict: true, plans: plans) == true)
        right.word = 3
        #expect(plans.comparison(for: Padded.self)?.equal(left, right, strict: false, plans: plans) == false)
    }

    @Test("Nesting: a struct in a tuple in a struct, each field by its rule")
    func nested() {
        struct Inner {
            var number: Int
            var action: () -> Void
        }
        struct Outer {
            var pair: (Inner, String)
        }
        #expect(same(Outer(pair: (Inner(number: 1) {}, "a")), Outer(pair: (Inner(number: 1) {}, "a"))) == true)
        #expect(same(Outer(pair: (Inner(number: 1) {}, "a")), Outer(pair: (Inner(number: 2) {}, "a"))) == false)
        #expect(same(Outer(pair: (Inner(number: 1) {}, "a")), Outer(pair: (Inner(number: 1) {}, "b"))) == false)
    }

    @Test("What has no comparison: an existential, a payload enum, another dynamic property")
    func refusals() {
        struct HoldsExistential {
            var value: any Sendable
        }
        enum Payload {
            case one(Int), two(String)
        }
        struct HoldsEnum {
            var value: Payload
        }
        struct Custom: DynamicProperty {
            var number = 0
        }
        struct Empty: DynamicProperty {}
        struct HoldsProperty {
            var value: Custom
        }
        struct HoldsEmptyProperty {
            var value: Empty
        }
        struct HoldsMetatype {
            var value: Int.Type?
        }
        #expect(plans.comparison(for: HoldsExistential.self) == nil)
        #expect(plans.comparison(for: HoldsEnum.self) == nil)
        #expect(plans.comparison(for: HoldsProperty.self) == nil)
        #expect(plans.comparison(for: HoldsEmptyProperty.self) == nil)
        #expect(plans.comparison(for: HoldsMetatype.self) == nil)
    }

    @Test("A struct whose metadata is gone has no comparison: it is the walk a hash takes")
    func strippedMetadata() {
        // What that walk refuses (a gap in a C struct, which may be a bitfield,
        // above all) is pinned by the plan's own tests.
        let stripped = unsafe ValueHashPlanBuilder(listFields: { _ in [] }, comparing: true)
        guard case .failure = unsafe stripped.items(for: Padded.self) else {
            Issue.record("a struct with no field metadata was given a comparison")
            return
        }
    }

    @Test("A view's fields, as an app's composite would hold them")
    func viewContent() {
        struct Row: View {
            let title: String
            let action: @MainActor @Sendable () -> Void
            var body: some View {
                VStack {
                    Text(verbatim: title)
                    Button(title, action: action)
                }
            }
        }
        #expect(plans.comparison(for: Row.self)?.holdsOpaque == true)
        #expect(same(Row(title: "a") {}, Row(title: "a") {}) == true)
        #expect(same(Row(title: "a") {}, Row(title: "b") {}) == false)
    }

    @Test("`@AppStorage` and `@SceneStorage` compare by key, store identity, codec and default")
    func storagePropertiesCompareAndHashCleanly() {
        struct Holder: View {
            @AppStorage("count") var count = 0
            @SceneStorage("tab") var tab = "inbox"
            var body: some View { EmptyView() }
        }
        struct NamedHolder {
            let count: AppStorage<Int>
            let tab: SceneStorage<String>
        }

        // Two freshly constructed views get new transient Lock boxes, yet compare equal
        // and hash equal so ValueMemo and FrameBodyKeep can serve them.
        let firstHolder = Holder()
        let secondHolder = Holder()
        #expect(same(firstHolder, secondHolder) == true)
        #expect(viewValueHash(firstHolder, plans: plans) != nil)
        #expect(viewValueHash(firstHolder, plans: plans) == viewValueHash(secondHolder, plans: plans))
        #expect(BodyKeep().mayKeepAcrossFrames(Holder.self))

        let storeA = MockStorageBackend()
        let storeB = MockStorageBackend()
        let sameA1 = NamedHolder(
            count: AppStorage(wrappedValue: 0, "k", store: storeA),
            tab: SceneStorage(wrappedValue: "a", "s", store: storeA))
        let sameA2 = NamedHolder(
            count: AppStorage(wrappedValue: 0, "k", store: storeA),
            tab: SceneStorage(wrappedValue: "a", "s", store: storeA))
        let diffStore = NamedHolder(
            count: AppStorage(wrappedValue: 0, "k", store: storeB),
            tab: SceneStorage(wrappedValue: "a", "s", store: storeA))
        let diffKey = NamedHolder(
            count: AppStorage(wrappedValue: 0, "other", store: storeA),
            tab: SceneStorage(wrappedValue: "a", "s", store: storeA))
        let diffDefault = NamedHolder(
            count: AppStorage(wrappedValue: 0, "k", store: storeA),
            tab: SceneStorage(wrappedValue: "b", "s", store: storeA))

        #expect(same(sameA1, sameA2) == true)
        #expect(same(sameA1, diffStore) == false)
        #expect(same(sameA1, diffKey) == false)
        #expect(same(sameA1, diffDefault) == false)

        #if canImport(Darwin)
            let defaultsA = AppStorage(wrappedValue: 0, "k", store: UserDefaults.standard)
            let defaultsB = AppStorage(wrappedValue: 0, "k", store: UserDefaults.standard)
            #expect(same(defaultsA, defaultsB) == true)
        #endif
    }
}
