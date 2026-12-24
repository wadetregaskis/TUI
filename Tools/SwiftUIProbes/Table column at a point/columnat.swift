// Which column AppKit's `NSTableView.column(at:)` gives for the cells of a column, the spacing between two, the
// margins, and the space below the rows: with `clickedColumn`, what a Mac app goes by to add to a table's menu for
// the column clicked. No window: the table is laid out by itself.
import AppKit
final class Source: NSObject, NSTableViewDataSource { func numberOfRows(in tableView: NSTableView) -> Int { 3 } }
MainActor.assumeIsolated {
    for style in [NSTableView.Style.plain, .inset, .fullWidth] {
        let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let source = Source()
        table.style = style
        table.intercellSpacing = NSSize(width: 10, height: 2)
        table.columnAutoresizingStyle = .noColumnAutoresizing
        for name in ["a", "b"] {
            let column = NSTableColumn(identifier: .init(name)); column.width = 80; table.addTableColumn(column)
        }
        table.dataSource = source
        table.reloadData(); table.tile()
        print("style", style.rawValue, "columns", table.rect(ofColumn: 0), table.rect(ofColumn: 1), "cell", table.frameOfCell(atColumn: 0, row: 0), table.frameOfCell(atColumn: 1, row: 0))
        var last = Int.min
        for x in stride(from: 0.5, to: 400, by: 1) {
            let c = table.column(at: NSPoint(x: x, y: 5)); if c != last { print("  y=5 from x", x, "column", c); last = c }
        }
        let first = table.rect(ofColumn: 0).midX
        print("  below the rows: column", table.column(at: NSPoint(x: first, y: 350)), "row", table.row(at: NSPoint(x: first, y: 350)))
    }
}
