import Foundation

// ---------------------------------------------------------------- colour

func mix3(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
    let u = max(0, min(1, t)); return (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u, a.2 + (b.2 - a.2) * u)
}
func mix3(_ a: (Double, Double, Double)) -> (Double, Double, Double) { a }

private let xtermColours: [(UInt8, Double, Double, Double)] = {
    var out: [(UInt8, Double, Double, Double)] = []
    let level: [Double] = [0, 95, 135, 175, 215, 255]
    for r in 0..<6 { for g in 0..<6 { for b in 0..<6 { out.append((UInt8(16 + r * 36 + g * 6 + b), level[r], level[g], level[b])) } } }
    for i in 0..<24 { let v = Double(8 + i * 10); out.append((UInt8(232 + i), v, v, v)) }
    return out
}()
nonisolated(unsafe) private var colourCache: [Int: UInt8] = [:]

// Nearest xterm colour, keeping the hue.
func xterm(_ rgb: (Double, Double, Double), _ x: Int, _ y: Int) -> UInt8 {
    let nudge = 0.0
    let r = max(0, min(255, rgb.0 + nudge)), g = max(0, min(255, rgb.1 + nudge)), b = max(0, min(255, rgb.2 + nudge))
    let key = Int(r) / 3 << 16 | Int(g) / 3 << 8 | Int(b) / 3
    if let hit = colourCache[key] { return hit }
    var best: UInt8 = 16, bestD = Double.infinity
    for (code, cr, cg, cb) in xtermColours {
        let d = (r - cr) * (r - cr) + (g - cg) * (g - cg) + (b - cb) * (b - cb)
        if d < bestD { bestD = d; best = code }
    }
    colourCache[key] = best
    return best
}

extension Canvas {
    mutating func sky(_ x: Int, _ y: Int, _ c: (Double, Double, Double)) { paint(x, y, r: c.0, g: c.1, b: c.2, fallback: xterm(c, x, y)) }
}
