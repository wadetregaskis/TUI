// What a timer and a stopwatch read at a maxPrecision that is not a whole
// number of the digits they show (250 ms, 25 ms, 750 ms), and when each next
// changes.
//   swiftc -target arm64-apple-macos15 precision.swift -o p && ./p
import Foundation
import SwiftUI

let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
func at(_ s: Double) -> Date { base.addingTimeInterval(s) }
let en = Locale(identifier: "en_US")
let times: [Double] = [0, 0.05, 0.1, 0.2, 0.25, 0.3, 0.45, 0.5, 0.55, 0.7, 0.75, 0.8, 0.95, 1, 1.1, 4.7, 4.8, 5, 9.7, 9.8, 9.95, 10]

func readings<F: DiscreteFormatStyle>(_ name: String, _ style: F) where F.FormatInput == Date, F.FormatOutput == AttributedString {
    print("== \(name)")
    for t in times {
        let next = style.discreteInput(after: at(t)).map { String(format: "%.4f", $0.timeIntervalSince(base)) } ?? "nil"
        let before = style.discreteInput(before: at(t)).map { String(format: "%.4f", $0.timeIntervalSince(base)) } ?? "nil"
        print("t=\(t) → \(String(style.format(at(t)).characters)) next=\(next) before=\(before)")
    }
}

for ms in [250, 25, 750, 300, 500, 100] {
    let p = Duration.milliseconds(ms)
    readings("stopwatch \(ms) ms", SystemFormatStyle.Stopwatch(startingAt: base, maxPrecision: p).locale(en))
    readings("countdown 10 s \(ms) ms", SystemFormatStyle.Timer(countingDownIn: base..<at(10), maxPrecision: p).locale(en))
    readings("count up 10 s \(ms) ms", SystemFormatStyle.Timer(countingUpIn: base..<at(10), maxPrecision: p).locale(en))
}

print("== how many digits each precision shows, at 1.234 s and 65.678 s")
for us in [100, 1_000, 5_000, 9_999, 10_000, 11_000, 15_000, 24_999, 25_000, 25_001, 26_000, 30_000, 31_000, 32_000, 33_000, 34_000, 40_000, 45_000, 50_000, 90_000, 99_000, 99_999, 100_000, 100_001, 101_000, 110_000, 150_000, 200_000, 250_000, 900_000, 999_999, 1_000_000, 1_000_001, 1_500_000, 2_000_000, 30_000_000] {
    let style = SystemFormatStyle.Stopwatch(startingAt: base, maxPrecision: .microseconds(us)).locale(en)
    let timer = SystemFormatStyle.Timer(countingDownIn: base..<at(100), maxPrecision: .microseconds(us)).locale(en)
    let next = style.discreteInput(after: at(1.234)).map { String(format: "%.4f", $0.timeIntervalSince(base)) } ?? "nil"
    print("\(us) µs → \(String(style.format(at(1.234)).characters)), \(String(style.format(at(65.678)).characters)); countdown of 100 s \(String(timer.format(at(1.234)).characters)); stopwatch's next=\(next)")
}
