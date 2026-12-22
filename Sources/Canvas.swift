import Foundation

@inline(__always) func hash(_ x: Int, _ y: Int, _ s: Int = 0) -> Double {
    var h = UInt64(bitPattern: Int64(x &* 374761393 &+ y &* 668265263 &+ s &* 2147483647))
    h = (h ^ (h >> 13)) &* 1274126177
    h ^= h >> 16
    return Double(h & 0xFFFF) / 65535
}

func noise(_ x: Double, _ y: Double, _ s: Int = 0) -> Double {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
    let a = hash(xi, yi, s), b = hash(xi + 1, yi, s), c = hash(xi, yi + 1, s), d = hash(xi + 1, yi + 1, s)
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}

func fbm(_ x: Double, _ y: Double, _ s: Int = 0, octaves: Int = 4) -> Double {
    var sum = 0.0, amp = 0.5, f = 1.0
    for o in 0..<octaves { sum += amp * noise(x * f, y * f, s + o * 17); amp *= 0.5; f *= 2.07 }
    return sum
}

// A character grid with a foreground and a background colour per cell, so scenes can be painted.
struct Canvas {
    let w: Int, h: Int
    var glyph: [Unicode.Scalar], fg: [UInt8], bg: [UInt8], wide: [Bool]
    var rgb: [UInt32] // a 24-bit background where one is painted (0 = none), for terminals that support it
    var fgRGB: [UInt32] // the same for the foreground
    nonisolated(unsafe) static var trueColor = {
        let env = ProcessInfo.processInfo.environment
        let c = (env["COLORTERM"] ?? "").lowercased()
        return c.contains("truecolor") || c.contains("24bit") || env["TERM_PROGRAM"] == "iTerm.app"
    }()

    init(_ w: Int, _ h: Int, background: UInt8 = 16) {
        self.w = w; self.h = h
        glyph = Array(repeating: " ", count: w * h)
        fg = Array(repeating: 250, count: w * h)
        bg = Array(repeating: background, count: w * h)
        wide = Array(repeating: false, count: w * h)
        rgb = Array(repeating: 0, count: w * h)
        fgRGB = Array(repeating: 0, count: w * h)
    }

    mutating func paint(_ x: Int, _ y: Int, r: Double, g: Double, b: Double, fallback: UInt8) {
        guard inside(x, y) else { return }
        let i = y * w + x
        bg[i] = fallback
        rgb[i] = 0x1000000 | UInt32(max(0, min(255, r))) << 16 | UInt32(max(0, min(255, g))) << 8 | UInt32(max(0, min(255, b)))
    }

    @inline(__always) func inside(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h }

    mutating func put(_ x: Int, _ y: Int, _ g: Unicode.Scalar, _ c: UInt8) {
        guard inside(x, y) else { return }
        glyph[y * w + x] = g; fg[y * w + x] = c; fgRGB[y * w + x] = 0
    }

    // A glyph in a 24-bit colour, with a 256-colour fallback.
    mutating func put(_ x: Int, _ y: Int, _ g: Unicode.Scalar, r: Double, g gr: Double, b: Double, fallback: UInt8) {
        guard inside(x, y) else { return }
        let i = y * w + x
        glyph[i] = g; fg[i] = fallback
        fgRGB[i] = 0x1000000 | UInt32(max(0, min(255, r))) << 16 | UInt32(max(0, min(255, gr))) << 8 | UInt32(max(0, min(255, b)))
    }

    mutating func paint(_ x: Int, _ y: Int, _ b: UInt8) {
        guard inside(x, y) else { return }
        bg[y * w + x] = b; rgb[y * w + x] = 0
    }

    mutating func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ b: UInt8, clear: Bool = true) {
        for y in max(0, y0)..<min(h, y1) { for x in max(0, x0)..<min(w, x1) {
            bg[y * w + x] = b
            if clear { glyph[y * w + x] = " " }
        }}
    }

    func background(_ x: Int, _ y: Int) -> UInt8 { inside(x, y) ? bg[y * w + x] : 16 }

    static func isWide(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        return (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE4F).contains(v) || (0xFF00...0xFF60).contains(v)
    }

    static func width(_ s: String) -> Int { s.unicodeScalars.reduce(0) { $0 + (isWide($1) ? 2 : 1) } }

    mutating func text(_ x: Int, _ y: Int, _ s: String, _ c: UInt8) {
        var cx = x
        for scalar in s.unicodeScalars {
            let two = Canvas.isWide(scalar)
            if two && cx + 1 >= w { break }
            put(cx, y, scalar, c)
            if two, inside(cx + 1, y) { wide[y * w + cx + 1] = true; glyph[y * w + cx + 1] = " "; bg[y * w + cx + 1] = background(cx, y) }
            cx += two ? 2 : 1
        }
    }

    // A multi-line sprite; spaces are transparent.
    mutating func sprite(_ x: Int, _ y: Int, _ rows: [String], _ c: UInt8) {
        for (dy, row) in rows.enumerated() {
            for (dx, g) in row.unicodeScalars.enumerated() where g != " " { put(x + dx, y + dy, g, c) }
        }
    }

    func render(color useColor: Bool) -> String {
        var out = ""
        out.reserveCapacity(w * h * 8)
        for y in 0..<h {
            if y > 0 { out += "\u{1b}[0m\r\n" }
            var lastF: UInt8 = 0, lastB: UInt8 = 0, lastRGB: UInt32 = 0, lastFRGB: UInt32 = 0, first = true
            for x in 0..<w {
                let i = y * w + x
                if wide[i] { continue }
                if useColor {
                    if Canvas.trueColor && rgb[i] != 0 {
                        if first || rgb[i] != lastRGB {
                            out += "\u{1b}[48;2;\((rgb[i] >> 16) & 255);\((rgb[i] >> 8) & 255);\(rgb[i] & 255)m"; lastRGB = rgb[i]; lastB = 0
                        }
                    } else if first || bg[i] != lastB || lastRGB != 0 { out += "\u{1b}[48;5;\(bg[i])m"; lastB = bg[i]; lastRGB = 0 }
                    if Canvas.trueColor && fgRGB[i] != 0 {
                        if glyph[i] != " " && (first || fgRGB[i] != lastFRGB) {
                            out += "\u{1b}[38;2;\((fgRGB[i] >> 16) & 255);\((fgRGB[i] >> 8) & 255);\(fgRGB[i] & 255)m"; lastFRGB = fgRGB[i]; lastF = 0
                        }
                    } else if first || (glyph[i] != " " && (fg[i] != lastF || lastFRGB != 0)) { out += "\u{1b}[38;5;\(fg[i])m"; lastF = fg[i]; lastFRGB = 0 }
                    first = false
                }
                out.unicodeScalars.append(glyph[i])
            }
        }
        if useColor { out += "\u{1b}[0m" }
        return out
    }
}
