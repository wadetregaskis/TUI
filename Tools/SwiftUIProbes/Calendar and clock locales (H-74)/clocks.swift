import SwiftUI
import AppKit
import Vision

// Which digits and separators SwiftUI's clock faces are drawn with outside
// English: `Text(timerInterval:)`, `Text(_:style: .timer)` and the
// `.timer`/`.stopwatch` system format styles, under de_DE, fi_FI, ar_SA and
// hi_IN@numbers=deva.
//
// Two read-backs. The format styles answer their own string (`format(_:)`),
// with no rendering. The two `Text` initialisers have no string to read, so
// each is drawn and compared, pixel for pixel, with `Text(verbatim:)` of each
// candidate spelling; the first match is printed. A paused timer interval
// shows a fixed value; the `.timer` style counts from a date half a second off
// a boundary, taken just before the render.
@MainActor func png<V: View>(_ v: V, locale: Locale) -> Data? {
    let r = ImageRenderer(content: v.padding(8).background(Color.white).environment(\.locale, locale))
    r.scale = 2
    guard let cg = r.cgImage else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}
@MainActor func match<V: View>(_ v: V, locale: Locale, _ candidates: [String]) -> String {
    let drawn = png(v, locale: locale)
    for c in candidates {
        if png(Text(verbatim: c), locale: locale) == drawn { return "= \(c.debugDescription)" }
        if png(Text(verbatim: c).monospacedDigit(), locale: locale) == drawn {
            return "= \(c.debugDescription) (monospaced digits)"
        }
    }
    return "no candidate matched " + candidates.map(\.debugDescription).joined(separator: ", ")
}
func plain(_ a: AttributedString) -> String { String(a.characters) }

@main struct P {
    @MainActor static func main() {
        _ = NSApplication.shared
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for id in ["en_US", "de_DE", "fi_FI", "ar_SA", "hi_IN@numbers=deva", "ar_EG", "fa_IR", "af_ZA", "lt_LT"] {
            let locale = Locale(identifier: id)
            // 1:02:05 and 5.25 s, the faces RICH-13 names.
            let timer = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(3725)).locale(locale)
            let up = SystemFormatStyle.Timer(countingUpIn: base..<base.addingTimeInterval(9000)).locale(locale)
            let stopwatch = SystemFormatStyle.Stopwatch(startingAt: base).locale(locale)
            let stopwatchHundredths = SystemFormatStyle.Stopwatch(startingAt: base, maxPrecision: .milliseconds(10))
                .locale(locale)
            print(id, "Timer down t=0:", plain(timer.format(base)).debugDescription)
            print(id, "Timer up t=3725.4:", plain(up.format(base.addingTimeInterval(3725.4))).debugDescription)
            print(id, "Stopwatch t=5.25:", plain(stopwatch.format(base.addingTimeInterval(5.25))).debugDescription)
            print(id, "Stopwatch(10 ms) t=5.25:",
                  plain(stopwatchHundredths.format(base.addingTimeInterval(5.25))).debugDescription)
            let pattern = Duration.TimeFormatStyle(pattern: .hourMinuteSecond).locale(locale)
            let fractional = Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 2, fractionalSecondsLength: 2))
                .locale(locale)
            let ascii = "1:02:05"
            let native = Duration.seconds(3725).formatted(pattern)
            print(id, "Duration.TimeFormatStyle 3725 s:", native.debugDescription,
                  "fraction 5.25 s:", Duration.milliseconds(5250).formatted(fractional).debugDescription)
            // A paused interval: 3725 s left whatever the clock says.
            let start = Date().addingTimeInterval(-10)
            let interval = Text(
                timerInterval: start...start.addingTimeInterval(3735), pauseTime: start.addingTimeInterval(10))
            print(id, "Text(timerInterval:) paused at 1:02:05", match(interval, locale: locale, [native, ascii]))
            let since = Text(Date().addingTimeInterval(-3725.5), style: .timer)
            print(id, "Text(_:style: .timer) 1:02:05 ago", match(since, locale: locale, [native, ascii]))
        }
        // Long faces: is a leading field of four digits grouped (`1,000:00:00`)?
        for id in ["en_US", "de_DE"] {
            let locale = Locale(identifier: id)
            let long = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(3_600_000)).locale(locale)
            print(id, "Timer down 1000 h:", plain(long.format(base)).debugDescription)
            let longMinutes = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(86_399), showsHours: false)
                .locale(locale)
            print(id, "Timer down 86399 s, no hours:", plain(longMinutes.format(base)).debugDescription)
            let watch = SystemFormatStyle.Stopwatch(startingAt: base).locale(locale)
            print(id, "Stopwatch t=3600000.5:", plain(watch.format(base.addingTimeInterval(3_600_000.5))).debugDescription)
            let start = Date().addingTimeInterval(-10)
            let hours = Text(
                timerInterval: start...start.addingTimeInterval(3_600_010), pauseTime: start.addingTimeInterval(10))
            let grouped = id == "de_DE" ? "1.000:00:00" : "1,000:00:00"
            print(id, "Text(timerInterval:) paused at 1000 h", match(hours, locale: locale, [grouped, "1000:00:00"]))
            let minutes = Text(
                timerInterval: start...start.addingTimeInterval(86_409), pauseTime: start.addingTimeInterval(10),
                showsHours: false)
            let groupedMinutes = id == "de_DE" ? "1.439:59" : "1,439:59"
            print(id, "Text(timerInterval:, showsHours: false) paused at 86399 s",
                  match(minutes, locale: locale, [groupedMinutes, "1439:59"]))
            let since = Text(Date().addingTimeInterval(-3_600_000.5), style: .timer)
            print(id, "Text(_:style: .timer) 1000 h ago", match(since, locale: locale, [grouped, "1000:00:00"]))
        }
    }
}
