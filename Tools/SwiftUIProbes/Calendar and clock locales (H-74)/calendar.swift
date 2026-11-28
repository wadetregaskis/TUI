import SwiftUI
import AppKit
import Vision

// What a graphical DatePicker spells its month and weekdays in, and which
// weekday it starts on, as `\.locale` and `\.calendar`'s own locale vary.
// Reads the NSDatePicker SwiftUI made (its locale, its calendar, that
// calendar's locale and first weekday), and OCR of what it drew.
@MainActor var keep: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize) -> NSHostingView<AnyView> {
    let h = NSHostingView(rootView: AnyView(v))
    h.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(
        contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless],
        backing: .buffered, defer: false)
    w.contentView = h
    w.orderFrontRegardless()
    keep.append(w)
    h.layoutSubtreeIfNeeded()
    return h
}
@MainActor func spin(_ s: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func pickers(_ v: NSView) -> [NSDatePicker] {
    var out: [NSDatePicker] = []
    if let p = v as? NSDatePicker { out.append(p) }
    for c in v.subviews { out += pickers(c) }
    return out
}
@MainActor func ocr(_ v: NSView) -> String {
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return "<no rep>" }
    v.cacheDisplay(in: v.bounds, to: rep)
    guard let cg = rep.cgImage else { return "<no image>" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["de-DE", "en-US"]
    try? VNImageRequestHandler(cgImage: cg).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " / ")
}
func cal(_ id: Calendar.Identifier = .gregorian, locale: String?) -> Calendar {
    var c = Calendar(identifier: id)
    c.timeZone = TimeZone(identifier: "UTC")!
    if let locale { c.locale = Locale(identifier: locale) }
    return c
}
func weekdayFour() -> Calendar {
    var c = cal(locale: "en_US")
    c.firstWeekday = 4
    return c
}
func describe(_ c: Calendar?) -> String {
    guard let c else { return "nil" }
    return "\(c.identifier) locale=\(c.locale?.identifier ?? "nil") firstWeekday=\(c.firstWeekday)"
}

struct Probe: View {
    @State var date = Date(timeIntervalSince1970: 1_792_065_600)  // 2026-10-15 12:00 UTC
    var body: some View {
        DatePicker("D", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
    }
}

@main struct P {
    @MainActor static func main() {
        _ = NSApplication.shared
        print("system locale", Locale.current.identifier, "autoupdating calendar", describe(Calendar.autoupdatingCurrent))
        print("fresh Calendar(identifier:) locale", Calendar(identifier: .gregorian).locale?.identifier ?? "nil")
        let cases: [(String, Locale?, Calendar?)] = [
            ("default env", nil, nil),
            ("locale de_DE, default calendar", Locale(identifier: "de_DE"), nil),
            ("locale de_DE, calendar locale en_US", Locale(identifier: "de_DE"), cal(locale: "en_US")),
            ("locale de_DE, calendar locale nil", Locale(identifier: "de_DE"), cal(locale: nil)),
            ("locale en_US, calendar locale de_DE", Locale(identifier: "en_US"), cal(locale: "de_DE")),
            ("locale de_DE, calendar = system locale", Locale(identifier: "de_DE"), cal(locale: Locale.current.identifier)),
            ("locale fr_FR, calendar locale en_US", Locale(identifier: "fr_FR"), cal(locale: "en_US")),
            ("locale de_DE, hebrew calendar locale nil", Locale(identifier: "de_DE"), cal(.hebrew, locale: nil)),
            ("locale de_DE, Calendar.autoupdatingCurrent", Locale(identifier: "de_DE"), Calendar.autoupdatingCurrent),
            ("locale de_DE, Calendar.current", Locale(identifier: "de_DE"), Calendar.current),
            ("locale de_DE, calendar en_US firstWeekday 4", Locale(identifier: "de_DE"), weekdayFour()),
            ("default locale, calendar en_US firstWeekday 4", nil, weekdayFour()),
        ]
        for (name, locale, calendar) in cases {
            var view = AnyView(Probe())
            if let calendar { view = AnyView(view.environment(\.calendar, calendar)) }
            if let locale { view = AnyView(view.environment(\.locale, locale)) }
            let h = host(view.padding(8).background(Color.white), size: CGSize(width: 300, height: 260))
            spin()
            let found = pickers(h)
            for p in found {
                print(name, "| picker locale=\(p.locale?.identifier ?? "nil") calendar:", describe(p.calendar))
            }
            if found.isEmpty { print(name, "| no NSDatePicker") }
            print(name, "| drawn:", ocr(h))
        }
    }
}
