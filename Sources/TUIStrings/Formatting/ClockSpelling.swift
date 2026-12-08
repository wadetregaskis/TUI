//  🖥️ TUI — A Terminal UI framework for Swift
//  ClockSpelling.swift
//
//  A clock face's fields spelled in a locale: `1:02:05`, `1.02.05` in
//  Finnish, `١:٠٢:٠٥` in Arabic, a stopwatch's `00:05,25` in German.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

// H-74: the probe's output is
// `Tools/SwiftUIProbes/Calendar and clock locales (H-74)/clocks.out`.
/// A clock face spelled as SwiftUI spells its timers and stopwatches: as
/// `Duration.TimeFormatStyle` writes it in `\.locale`, with the locale's
/// digits, time separator, decimal separator and padding, and the leading
/// field never grouped (`1000:00:00`, not `1,000:00:00`). Measured on macOS 15
/// for `Text(timerInterval:)`, `Text(_:style: .timer)` and the `.timer` and
/// `.stopwatch` format styles, under `de_DE`, `fi_FI`, `ar_SA`,
/// `hi_IN@numbers=deva`, `fa_IR`, `af_ZA` and `lt_LT`.
///
/// Which value a face shows (its rounding, its fields, its fraction) is the
/// caller's; this only spells the fields it is given.
///
/// Not formatted through the style each time, which costs about 13 µs a face
/// against well under one for the ASCII face, and a stopwatch is spelled every
/// frame it shows: a locale's digits and separators are read from the style
/// once, and an ASCII face is rewritten in them. A locale whose faces that
/// rewriting cannot reproduce, because its pattern pads a field the face would
/// not (`01:02:05` in `af_ZA`), is formatted through the style every time.
/// The two agree for every locale Foundation lists (`ClockSpellingTests`).
package enum ClockSpelling {
    /// The fields a face shows.
    package enum Fields: Sendable {
        /// `h:mm:ss`.
        case hourMinuteSecond
        /// `m:ss`, the minutes running past 59.
        case minuteSecond
        /// `h:mm`.
        case hourMinute
    }

    /// The face of `fields`, whose values are `values` (the leading one
    /// uncapped), in `locale`.
    ///
    /// - Parameters:
    ///   - padsLeading: Whether the leading field takes two digits, as a
    ///     stopwatch's does (`00:05`) and a timer's does not (`0:05`).
    ///   - fraction: The fraction of a second, in units of
    ///     `1/10^fractionDigits`, shown after the seconds when
    ///     `fractionDigits` is above zero.
    package static func face(
        _ fields: Fields, values: [Int], padsLeading: Bool, fraction: Int = 0, fractionDigits: Int = 0,
        locale: Locale
    ) -> String {
        let ascii = asciiFace(values: values, padsLeading: padsLeading, fraction: fraction, digits: fractionDigits)
        switch store.symbols(locale.identifier) {
        case .ascii:
            return ascii
        case .mapped(let symbols):
            return symbols.spell(ascii, fields: fields)
        case .formatted:
            return formatted(
                fields, values: values, padsLeading: padsLeading, fraction: fraction, digits: fractionDigits,
                locale: locale)
        }
    }

    /// The face with ASCII digits, `:` and `.`.
    static func asciiFace(values: [Int], padsLeading: Bool, fraction: Int, digits: Int) -> String {
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        var face = ""
        for (index, value) in values.enumerated() {
            let value = max(0, value)
            if index > 0 { face += ":" }
            face += index > 0 || padsLeading ? two(value) : "\(value)"
        }
        guard digits > 0 else { return face }
        let fraction = String(max(0, fraction))
        return face + "." + String(repeating: "0", count: max(0, digits - fraction.count)) + fraction
    }

    /// The face through `Duration.TimeFormatStyle` itself: what SwiftUI writes.
    static func formatted(
        _ fields: Fields, values: [Int], padsLeading: Bool, fraction: Int, digits: Int, locale: Locale
    ) -> String {
        let padding = padsLeading ? 2 : 1
        let pattern: Duration.TimeFormatStyle.Pattern
        let seconds: Int64
        switch fields {
        case .hourMinuteSecond:
            pattern = .hourMinuteSecond(padHourToLength: padding, fractionalSecondsLength: digits)
            seconds = Self.seconds(values, [3_600, 60, 1])
        case .minuteSecond:
            pattern = .minuteSecond(padMinuteToLength: padding, fractionalSecondsLength: digits)
            seconds = Self.seconds(values, [60, 1])
        case .hourMinute:
            pattern = .hourMinute(padHourToLength: padding, roundSeconds: .down)
            seconds = Self.seconds(values, [3_600, 60])
        }
        // A fraction of `10^-digits` seconds, in attoseconds: exact, so the
        // style's own rounding of the fraction never moves it.
        var unit: Int64 = 1_000_000_000_000_000_000
        for _ in 0..<min(max(0, digits), 18) { unit /= 10 }
        let duration = Duration(
            secondsComponent: seconds, attosecondsComponent: digits > 0 ? Int64(clamping: max(0, fraction)) * unit : 0)
        return duration.formatted(Duration.TimeFormatStyle(pattern: pattern).grouping(.never).locale(locale))
    }

    /// `values`, each so many seconds, summed without overflowing.
    private static func seconds(_ values: [Int], _ lengths: [Int64]) -> Int64 {
        var total: Int64 = 0
        for (value, length) in zip(values, lengths) {
            let (scaled, overflows) = Int64(clamping: max(0, value)).multipliedReportingOverflow(by: length)
            let (sum, carries) = total.addingReportingOverflow(scaled)
            guard !overflows, !carries else { return .max }
            total = sum
        }
        return total
    }

    // MARK: A locale's symbols

    /// How a locale's faces are spelled.
    enum Spelling: Sendable, Equatable {
        /// With ASCII digits, `:` and `.`: as TUI builds a face.
        case ascii
        /// With the locale's digits and separators, put for TUI's.
        case mapped(Symbols)
        /// Through `Duration.TimeFormatStyle`, which the symbols cannot
        /// reproduce.
        case formatted
    }

    /// A locale's digits, and the separators each kind of face puts between
    /// its fields and before a fraction.
    struct Symbols: Sendable, Equatable {
        /// The digits zero to nine.
        var digits: [String]
        /// `h:mm:ss`'s two separators.
        var hourSeparator: String
        var minuteSeparator: String
        /// `m:ss`'s.
        var minuteSecondSeparator: String
        /// `h:mm`'s.
        var hourMinuteSeparator: String
        var decimalSeparator: String

        /// `ascii`, a face of `fields` with ASCII digits, `:` and `.`, in these.
        func spell(_ ascii: String, fields: Fields) -> String {
            var spelled = ""
            var separators = 0
            for scalar in ascii.unicodeScalars {
                switch scalar {
                case "0"..."9":
                    spelled += digits[Int(scalar.value - 48)]
                case ":":
                    switch fields {
                    case .hourMinuteSecond: spelled += separators == 0 ? hourSeparator : minuteSeparator
                    case .minuteSecond: spelled += minuteSecondSeparator
                    case .hourMinute: spelled += hourMinuteSeparator
                    }
                    separators += 1
                case ".":
                    spelled += decimalSeparator
                default:
                    spelled.unicodeScalars.append(scalar)
                }
            }
            return spelled
        }
    }

    /// Reads `locale`'s symbols from three faces of the style itself,
    /// `1:23:45.67`, `8:09.00` and `1:23`, each of which must come back with
    /// one character a digit or a separator, as they would in ASCII, and the
    /// digits must agree across the three. A locale whose faces do not is
    /// `.formatted`.
    static func spelling(of locale: Locale) -> Spelling {
        func face(_ fields: Fields, _ values: [Int], fraction: Int, digits: Int) -> [Character] {
            Array(formatted(fields, values: values, padsLeading: false, fraction: fraction, digits: digits, locale: locale))
        }
        let long = face(.hourMinuteSecond, [1, 23, 45], fraction: 67, digits: 2)
        let short = face(.minuteSecond, [8, 9], fraction: 0, digits: 2)
        let hours = face(.hourMinute, [1, 23], fraction: 0, digits: 0)
        guard long.count == 10, short.count == 7, hours.count == 4 else { return .formatted }
        var digits = Array(repeating: "", count: 10)
        for (digit, index) in [(1, 0), (2, 2), (3, 3), (4, 5), (5, 6), (6, 8), (7, 9)] {
            digits[digit] = String(long[index])
        }
        digits[8] = String(short[0])
        digits[0] = String(short[2])
        digits[9] = String(short[3])
        let symbols = Symbols(
            digits: digits, hourSeparator: String(long[1]), minuteSeparator: String(long[4]),
            minuteSecondSeparator: String(short[1]), hourMinuteSeparator: String(hours[1]),
            decimalSeparator: String(long[7]))
        // Each face must be what the symbols make of its ASCII spelling.
        let faces: [(Fields, [Int], Int, Int, [Character])] = [
            (.hourMinuteSecond, [1, 23, 45], 67, 2, long), (.minuteSecond, [8, 9], 0, 2, short),
            (.hourMinute, [1, 23], 0, 0, hours),
        ]
        for (fields, values, fraction, fractionDigits, face) in faces {
            let ascii = asciiFace(values: values, padsLeading: false, fraction: fraction, digits: fractionDigits)
            guard symbols.spell(ascii, fields: fields) == String(face) else { return .formatted }
        }
        // Three statements, typed: as one `&&` expression it took past the guard build's
        // 2,000 solver scopes (batch 91).
        let asciiDigits: [String] = (0...9).map { String($0) }
        let separators: [String] = [
            symbols.hourSeparator, symbols.minuteSeparator, symbols.minuteSecondSeparator, symbols.hourMinuteSeparator,
        ]
        let colonsOnly: Bool = separators.allSatisfy { (separator: String) -> Bool in separator == ":" }
        let isASCII: Bool = symbols.digits == asciiDigits && colonsOnly && symbols.decimalSeparator == "."
        return isASCII ? .ascii : .mapped(symbols)
    }

    /// The locales' spellings, by identifier.
    ///
    /// A static, and not a singleton in the sense of the project's "No
    /// Singletons" rule: a private, bounded memo of a pure function, keyed by
    /// everything it reads (the locale's identifier, from which `spelling(of:)`
    /// rebuilds the locale), so nothing outside it can tell a hit from a miss.
    /// `CalendarMonthTitle` and the ASCII palette's search index are the
    /// precedents.
    private static let store = Store()

    private final class Store: Sendable {
        private struct State {
            var spellings: [String: Spelling] = [:]
            var order: [String] = []
        }

        private let state = Mutex(State())
        private let capacity = 16

        func symbols(_ identifier: String) -> Spelling {
            if let known = state.withLock({ $0.spellings[identifier] }) { return known }
            // Read outside the lock: three formats, and two threads reading one
            // locale write the same answer.
            let spelling = ClockSpelling.spelling(of: Locale(identifier: identifier))
            state.withLock { state in
                guard state.spellings.updateValue(spelling, forKey: identifier) == nil else { return }
                state.order.append(identifier)
                if state.order.count > capacity {
                    state.spellings.removeValue(forKey: state.order.removeFirst())
                }
            }
            return spelling
        }
    }
}
