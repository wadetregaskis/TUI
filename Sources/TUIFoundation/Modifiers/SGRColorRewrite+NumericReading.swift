//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRColorRewrite+NumericReading.swift
//
//  Created by Wade Tregaskis
//  License: MIT

extension SGRColorRewrite {
    /// Reports every colour in `sequence` (`ESC[…m`), allocation-free, using
    /// ``SGRState/forEachParameter(in:_:)`` so semicolon and colon forms follow
    /// the same reading as `SGRState.apply`.
    static func readingNumericColors(_ sequence: String, _ report: (ColorSlot, Color?) -> Void) -> Bool {
        unsafe sequence.withUTF8Buffer { unsafe readingNumericColors(utf8: $0, report) }
    }

    /// ``readingNumericColors(_:_:)`` of a sequence's bytes.
    static func readingNumericColors(
        utf8 bytes: UnsafeBufferPointer<UInt8>, _ report: (ColorSlot, Color?) -> Void
    ) -> Bool {
        guard bytes.count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
            unsafe bytes[bytes.count - 1] == 0x6D
        else {
            return false
        }
        let parameters = unsafe UnsafeBufferPointer(rebasing: bytes[2..<(bytes.count - 1)])
        unsafe SGRState.forEachParameter(in: parameters) { parameter, _ in
            switch parameter {
            case .code(0):
                report(.reset, nil)
            case .code(let code) where (30...37).contains(code) || (90...97).contains(code)
                || (40...47).contains(code) || (100...107).contains(code):
                let isBackground = (40...47).contains(code) || (100...107).contains(code)
                let isBright = code >= 90
                let base = code - (isBright ? (isBackground ? 100 : 90) : (isBackground ? 40 : 30))
                if let color = basicColor(base: base, isBright: isBright) {
                    report(isBackground ? .background : .foreground, color)
                }
            case .code(39):
                report(.foreground, nil)
            case .code(49):
                report(.background, nil)
            case .colour(let slot, let colour?, _):
                let colorSlot: ColorSlot = slot == 38 ? .foreground : (slot == 48 ? .background : .underline)
                switch colour {
                case .indexed(let index):
                    report(colorSlot, .palette256(index))
                // swiftlint:disable:next framework_colour_literal - a colour read back out of an escape, not ink
                case .rgb(let red, let green, let blue):
                    // swiftlint:disable:next framework_colour_literal - a colour read back out of an escape, not ink
                    report(colorSlot, .rgb(red, green, blue))
                case .named:
                    break
                }
            default:
                break
            }
            return true
        }
        return true
    }
}
