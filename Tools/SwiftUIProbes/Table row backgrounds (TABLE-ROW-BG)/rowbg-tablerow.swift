import SwiftUI

// TABLE-ROW-BG: does `.listRowBackground(_:)` apply to a `TableRow`? Expected
// not to compile: it is a `View` modifier, and `TableRowContent` is not a View.
//
//   xcrun swiftc -typecheck -target arm64-apple-macos15.0 rowbg-tablerow.swift 2> rowbg-tablerow.out

struct Item: Identifiable { let id: Int }

struct Rows: View {
    var body: some View {
        Table(of: Item.self) {
            TableColumn("ID") { item in Text(String(item.id)) }
        } rows: {
            TableRow(Item(id: 1)).listRowBackground(Color.red)
        }
    }
}
