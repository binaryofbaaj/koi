import Foundation

typealias RGB = (Double, Double, Double)

// ---------------------------------------------------------------- the varieties

enum Variety: String, Codable, CaseIterable {
    case kohaku, sanke, showa, ogon, asagi, tancho, chagoi, kigoi

    var japanese: String {
        switch self {
        case .kohaku: "紅白"; case .sanke: "三色"; case .showa: "昭和"; case .ogon: "黄金"
        case .asagi: "浅黄"; case .tancho: "丹頂"; case .chagoi: "茶鯉"; case .kigoi: "黄鯉"
        }
    }

    // Colour of the fish at a point along its body (u: 0 head → 1 tail) and across it (v: −1…1).
    func colour(u: Double, v: Double, seed: Int) -> RGB {
        let white: RGB = (244, 240, 232), red: RGB = (222, 66, 38), black: RGB = (30, 28, 32)
        let s = Double(seed % 97)
        let n = fbm(u * 3.2 + s, v * 1.1 + s * 0.3, seed, octaves: 2)
        switch self {
        case .kohaku: return u > 0.08 && n > 0.47 ? red : white                                // red patches on white
        case .sanke: return n > 0.5 && u > 0.08 ? red : noise(u * 7, v * 2.5, seed + 3) > 0.74 && u > 0.2 ? black : white
        case .showa: return noise(u * 4, v * 1.6, seed + 5) > 0.5 ? black : n > 0.5 ? red : white
        case .ogon: return mix3((226, 182, 70), (252, 230, 150), (1 - abs(v)) * 0.8)               // metallic gold
        case .asagi:                                                                            // blue net, red sides
            if abs(v) > 0.62 { return (210, 100, 60) }
            let net = abs(sin(u * 40 + v * 6)) * abs(sin(u * 40 - v * 6))
            return net < 0.15 ? (96, 122, 150) : (164, 186, 204)
        case .tancho: return u > 0.06 && u < 0.2 && abs(v) < 0.55 ? (214, 44, 36) : white        // one red crown
        case .chagoi: return mix3((128, 94, 58), (176, 136, 90), (1 - abs(v)) * 0.7)
        case .kigoi: return mix3((222, 180, 56), (244, 212, 112), (1 - abs(v)) * 0.7)
        }
    }
}

// ---------------------------------------------------------------- what's kept between visits

struct FishRecord: Codable { var variety: Variety, hatched: Double, seed: Int, meals: Int }

struct PondRecord: Codable {
    var fish: [FishRecord]
    var made: Double
    var visits: Int

    private static var home: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) }
    static var file: URL { home.appendingPathComponent(".local/state/koi/pond.json") }

    static func load() -> PondRecord {
        if let data = try? Data(contentsOf: file), let p = try? JSONDecoder().decode(PondRecord.self, from: data) { return p }
        let now = Date().timeIntervalSince1970
        return PondRecord(fish: [FishRecord(variety: .kohaku, hatched: now - 86400 * 3, seed: Int.random(in: 1...99999), meals: 0),
                                 FishRecord(variety: .ogon, hatched: now - 86400 * 2, seed: Int.random(in: 1...99999), meals: 0),
                                 FishRecord(variety: .asagi, hatched: now - 86400, seed: Int.random(in: 1...99999), meals: 0)],
                          made: now, visits: 0)
    }

    func save() {
        try? FileManager.default.createDirectory(at: PondRecord.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: PondRecord.file) }
    }

    // A new fry every few days, up to nine.
    mutating func hatchIfDue(now: Double) -> Variety? {
        guard fish.count < 9, let youngest = fish.map(\.hatched).max(), now - youngest > 86400 * 3.5 else { return nil }
        let have = Set(fish.map(\.variety))
        let v = Variety.allCases.first { !have.contains($0) } ?? Variety.allCases.randomElement()!
        fish.append(FishRecord(variety: v, hatched: now, seed: Int.random(in: 1...99999), meals: 0))
        return v
    }
}

// ---------------------------------------------------------------- fish in motion
// Everything below works in pixels: a terminal cell is one pixel wide and two tall, so pixels are square.

struct Fish {
    var record: FishRecord
    var x: Double, y: Double, heading: Double, speed: Double
    var trail: [(Double, Double)]   // where the head has been, one pixel apart: the body follows it
    var target: (Double, Double)
    var phase: Double

    // Length grows over the weeks: fry are small, old koi are long.
    func length(now: Double) -> Int {
        let days = (now - record.hatched) / 86400
        return min(30, 12 + Int(days * 0.55) + record.meals / 20)
    }
}

struct Ripple { var x: Double, y: Double, born: Double }
struct Pellet { var x: Double, y: Double, born: Double }

final class Pond {
    var w: Int, h: Int                // in pixels
    var fish: [Fish] = []
    var ripples: [Ripple] = []
    var pellets: [Pellet] = []
    var record: PondRecord
    var startle = 0.0                 // 0 calm … 1 scattering
    private var px: [RGB]

    init(w: Int, h: Int, record: PondRecord) {
        self.w = w; self.h = h; self.record = record
        px = Array(repeating: (0, 0, 0), count: w * h)
        for r in record.fish { fish.append(spawn(r)) }
    }

    private func spawn(_ r: FishRecord) -> Fish {
        let x = Double.random(in: 0.2...0.8) * Double(w), y = Double.random(in: 0.2...0.8) * Double(h)
        return Fish(record: r, x: x, y: y, heading: Double.random(in: 0...(2 * .pi)), speed: 4, trail: Array(repeating: (x, y), count: 40),
                    target: (x, y), phase: Double.random(in: 0...6))
    }

    func add(_ r: FishRecord) { fish.append(spawn(r)) }

    func resize(w: Int, h: Int) {
        let sx = Double(w) / Double(max(1, self.w)), sy = Double(h) / Double(max(1, self.h))
        self.w = w; self.h = h
        px = Array(repeating: (0, 0, 0), count: w * h)
        for i in fish.indices {
            fish[i].x *= sx; fish[i].y *= sy
            fish[i].trail = fish[i].trail.map { ($0.0 * sx, $0.1 * sy) }
            fish[i].target = (fish[i].target.0 * sx, fish[i].target.1 * sy)
        }
    }

    private var margin: Double { min(Double(w), Double(h)) * 0.12 + 4 }
    private func somewhere() -> (Double, Double) {
        (Double.random(in: margin...(Double(w) - margin)), Double.random(in: margin...(Double(h) - margin)))
    }

    func feed(now: Double) {
        let (cx, cy) = somewhere()
        for _ in 0..<Int.random(in: 6...10) {
            pellets.append(Pellet(x: cx + Double.random(in: -10...10), y: cy + Double.random(in: -6...6), born: now))
        }
        ripples.append(Ripple(x: cx, y: cy, born: now))
    }

    func touch(x: Double, y: Double, now: Double) {
        ripples.append(Ripple(x: x, y: y, born: now))
        for i in fish.indices where hypot(fish[i].x - x, fish[i].y - y) < 30 { // dart away from the touch
            let away = atan2(fish[i].y - y, fish[i].x - x)
            fish[i].target = (fish[i].x + cos(away) * 50, fish[i].y + sin(away) * 50)
            fish[i].speed = 30
        }
    }

    func step(dt: Double, now: Double) {
        let calmSpeed = 4.5 + startle * 22
        for i in fish.indices {
            var f = fish[i]
            if let p = pellets.min(by: { hypot($0.x - f.x, $0.y - f.y) < hypot($1.x - f.x, $1.y - f.y) }), startle < 0.6 {
                f.target = (p.x, p.y)
            } else if hypot(f.target.0 - f.x, f.target.1 - f.y) < 5 || Double.random(in: 0...1) < dt * (0.06 + startle * 1.5) {
                f.target = somewhere()
            }
            // gentle avoidance, so the fish don't pile up on each other
            var push = (0.0, 0.0)
            for j in fish.indices where j != i {
                let dx = f.x - fish[j].x, dy = f.y - fish[j].y, d = hypot(dx, dy)
                let room = Double(f.length(now: now) + fish[j].length(now: now)) * 0.55
                if d < room && d > 0.01 { push.0 += dx / d * (room - d); push.1 += dy / d * (room - d) }
            }
            let want = atan2(f.target.1 - f.y + push.1 * 2, f.target.0 - f.x + push.0 * 2)
            var turn = want - f.heading
            while turn > .pi { turn -= 2 * .pi }; while turn < -.pi { turn += 2 * .pi }
            f.heading += max(-1, min(1, turn)) * dt * (1.3 + startle * 3)
            f.speed += (calmSpeed - f.speed) * dt * 0.8
            f.x += cos(f.heading) * f.speed * dt
            f.y += sin(f.heading) * f.speed * dt
            // turn back before the stones
            let m = margin * 0.5
            if f.x < m || f.x > Double(w) - m || f.y < m || f.y > Double(h) - m { f.target = (Double(w) / 2, Double(h) / 2) }
            f.x = max(2, min(Double(w) - 3, f.x)); f.y = max(2, min(Double(h) - 3, f.y))
            f.phase += dt * (2.2 + f.speed * 0.35)
            while hypot(f.trail[0].0 - f.x, f.trail[0].1 - f.y) >= 1 { // lay down the spine a pixel at a time
                let a = atan2(f.y - f.trail[0].1, f.x - f.trail[0].0)
                f.trail.insert((f.trail[0].0 + cos(a), f.trail[0].1 + sin(a)), at: 0)
                f.trail.removeLast()
            }
            if let k = pellets.firstIndex(where: { hypot($0.x - f.x, $0.y - f.y) < 2.5 }) {
                pellets.remove(at: k); f.record.meals += 1
                ripples.append(Ripple(x: f.x, y: f.y, born: now))
                if let r = record.fish.firstIndex(where: { $0.seed == f.record.seed }) { record.fish[r].meals += 1 }
            }
            fish[i] = f
        }
        ripples.removeAll { now - $0.born > 3 }
        pellets.removeAll { now - $0.born > 90 }
    }

    // ---------------------------------------------------------------- drawing

    @inline(__always) private func blend(_ x: Int, _ y: Int, _ c: RGB, _ a: Double) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        px[y * w + x] = a >= 1 ? c : mix3(px[y * w + x], c, a)
    }

    private func disc(_ cx: Double, _ cy: Double, _ r: Double, _ c: RGB, _ a: Double) {
        for y in Int(cy - r - 1)...Int(cy + r + 1) { for x in Int(cx - r - 1)...Int(cx + r + 1) {
            let d = hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - cy)
            if d < r { blend(x, y, c, a * min(1, (r - d) * 1.5)) }
        }}
    }

    private func paintWater(now: Double, night: Bool) {
        let water: RGB = night ? (12, 30, 38) : (30, 84, 88), deep: RGB = night ? (5, 14, 20) : (14, 46, 56)
        let stone: RGB = night ? (40, 38, 34) : (104, 98, 84)
        let m = margin
        for y in 0..<h { for x in 0..<w {
            let fx = Double(x), fy = Double(y)
            let edge = min(fx, Double(w) - 1 - fx, fy, Double(h) - 1 - fy)
            let wobble = fbm(fx / 9, fy / 9, 41, octaves: 2) * m * 0.5
            var col: RGB
            if edge < m * 0.45 + wobble - m * 0.25 { // the stone rim, in rounded pebbles
                let peb = noise(fx / 3.2, fy / 3.2, 7)
                col = mix3(stone, (stone.0 * 1.35, stone.1 * 1.35, stone.2 * 1.3), peb)
                if peb < 0.22 { col = (col.0 * 0.6, col.1 * 0.6, col.2 * 0.6) }
            } else {
                let depth = min(1, (edge - m * 0.3) / (m * 1.8))
                col = mix3(mix3(stone, water, 0.75), mix3(water, deep, fbm(fx / 40, fy / 40, 3)), depth)
                // light dancing on the bottom
                let caustic = fbm(fx / 9 + now * 0.15, fy / 9 - now * 0.1, 9, octaves: 3)
                if caustic > 0.58 { col = mix3(col, night ? (44, 76, 96) : (130, 190, 176), min(0.55, (caustic - 0.58) * 2.2)) }
            }
            px[y * w + x] = col
        }}
    }

    func draw(into c: inout Canvas, rows: Int, now: Double, night: Bool) {
        paintWater(now: now, night: night)
        let dim = night ? 0.5 : 1.0
        // shadows on the bottom, then the fish, oldest first so the young swim on top
        let order = fish.sorted { $0.record.hatched < $1.record.hatched }
        for f in order {
            let len = f.length(now: now)
            for i in stride(from: 0, to: len, by: 2) {
                let p = f.trail[min(f.trail.count - 1, i)]
                disc(p.0 + 3, p.1 + 3, Double(len) * 0.11 * (1 - Double(i) / Double(len) * 0.6), night ? (2, 6, 10) : (10, 32, 40), 0.45)
            }
        }
        for f in order { drawFish(f, now: now, dim: dim) }
        for p in pellets { disc(p.x, p.y, 1.0, (196, 150, 96), 1) }
        // lily pads, drifting very slowly
        for k in 0..<max(2, (w * h) / 3500) {
            let r = 5.0 + hash(k, 3, 77) * 4
            var cx = (hash(k, 1, 77) * Double(w) + now * 0.08 * (k % 2 == 0 ? 1 : -1)).truncatingRemainder(dividingBy: Double(w))
            if cx < 0 { cx += Double(w) }
            let cy = Double(h) * (0.18 + 0.64 * hash(k, 2, 77)), notch = hash(k, 4, 77) * 2 * .pi
            for y in Int(cy - r)...Int(cy + r) { for x in Int(cx - r)...Int(cx + r) {
                let dx = Double(x) - cx, dy = Double(y) - cy, d = hypot(dx, dy)
                var a = atan2(dy, dx) - notch; while a < -.pi { a += 2 * .pi }; while a > .pi { a -= 2 * .pi }
                guard d < r, abs(a) > 0.35 || d < 1 else { continue }
                let vein = abs(sin(atan2(dy, dx) * 7)) < 0.18 && d > 1.5
                blend(x, y, vein ? (88, 146, 70) : d > r - 1.2 ? (58, 112, 52) : (72, 132, 60), 1)
                if night { blend(x, y, (6, 14, 10), 0.6) }
            }}
            if k % 2 == 0 { // a flower
                let fx = cx - r * 0.2, fy = cy + r * 0.1
                let petals: [RGB] = [(240, 180, 200), (250, 214, 226), (236, 160, 186)]
                for (i, pc) in petals.enumerated() { disc(fx, fy, 2.6 - Double(i) * 0.8, pc, 1) }
                disc(fx, fy, 0.6, (248, 220, 110), 1)
            }
        }
        for r in ripples { // rings spreading over the surface
            let radius = (now - r.born) * 16, a = max(0, 0.35 - (now - r.born) * 0.12)
            let steps = Int(radius * 6.3) + 8
            for s in 0..<steps {
                let t = Double(s) / Double(steps) * 2 * .pi
                blend(Int(r.x + cos(t) * radius), Int(r.y + sin(t) * radius), (200, 226, 226), a)
            }
        }
        // into the terminal: two pixels per cell, the top one as ▀ and the bottom one as the background
        for y in 0..<rows { for x in 0..<min(c.w, w) {
            let top = px[min(h - 1, y * 2) * w + x], bottom = px[min(h - 1, y * 2 + 1) * w + x]
            c.sky(x, y, bottom)
            c.put(x, y, "▀", r: top.0, g: top.1, b: top.2, fallback: xterm(top, x, y * 2))
        }}
    }

    private func drawFish(_ f: Fish, now: Double, dim: Double) {
        let len = f.length(now: now)
        let thick = Double(len) * 0.115   // half-width at the shoulders
        // the spine, bent by the swimming wave
        var spine: [(Double, Double, Double)] = [] // x, y, angle
        for i in 0..<len {
            let p = f.trail[min(f.trail.count - 1, i)], q = f.trail[min(f.trail.count - 1, i + 1)]
            let ang = atan2(p.1 - q.1, p.0 - q.0)
            let u = Double(i) / Double(len - 1)
            let wave = sin(f.phase - u * 5) * u * u * thick * 0.9
            spine.append((p.0 - sin(ang) * wave, p.1 + cos(ang) * wave, ang))
        }
        func width(_ u: Double) -> Double { // a koi's outline: round head, full shoulders, slim tail stem
            u < 0.12 ? thick * (0.62 + u / 0.12 * 0.38) : u < 0.4 ? thick : thick * max(0.2, 1 - (u - 0.4) / 0.6 * 0.85)
        }
        let tone: (RGB) -> RGB = { ($0.0 * dim, $0.1 * dim, $0.2 * dim) }
        // pectoral fins: translucent, flapping slowly
        let fin = spine[Int(Double(len) * 0.22)], flap = 0.6 + sin(f.phase * 0.7) * 0.3
        for side in [-1.0, 1.0] {
            let a = fin.2 + side * (.pi / 2 + flap * 0.6)
            for k in 0..<Int(thick * 2.2) {
                let d = thick * 0.8 + Double(k) * 0.6
                disc(fin.0 + cos(a) * d - cos(fin.2) * Double(k) * 0.4, fin.1 + sin(a) * d - sin(fin.2) * Double(k) * 0.4, 1.1, tone((230, 228, 222)), 0.25)
            }
        }
        // the tail: a fan behind the last segment
        let tail = spine[len - 1], swish = sin(f.phase - 5) * 0.5
        for k in 0..<Int(thick * 2.4) {
            for side in [-1.0, 1.0] {
                let a = tail.2 + .pi + side * 0.4 + swish
                let d = Double(k) * 0.75
                disc(tail.0 + cos(a) * d, tail.1 + sin(a) * d, 0.8 + Double(k) * 0.08, tone((232, 228, 220)), 0.28)
            }
        }
        // the body, pixel by pixel: find the nearest spine point and colour by position along and across it
        let minX = Int(spine.map(\.0).min()! - thick - 2), maxX = Int(spine.map(\.0).max()! + thick + 2)
        let minY = Int(spine.map(\.1).min()! - thick - 2), maxY = Int(spine.map(\.1).max()! + thick + 2)
        guard minX < w, minY < h, maxX >= 0, maxY >= 0 else { return }
        for y in max(0, minY)...min(h - 1, maxY) { for x in max(0, minX)...min(w - 1, maxX) {
            let fx = Double(x) + 0.5, fy = Double(y) + 0.5
            var best = Double.infinity, bi = 0
            for (i, s) in spine.enumerated() { let d = (fx - s.0) * (fx - s.0) + (fy - s.1) * (fy - s.1); if d < best { best = d; bi = i } }
            let u = Double(bi) / Double(len - 1), wdt = width(u), d = sqrt(best)
            guard d < wdt else { continue }
            let s = spine[bi]
            let side = (fx - s.0) * -sin(s.2) + (fy - s.1) * cos(s.2) // signed distance across the body
            let v = max(-1, min(1, side / wdt))
            var col = f.record.variety.colour(u: u, v: v, seed: f.record.seed)
            let shade = 0.78 + 0.22 * sqrt(max(0, 1 - v * v)) // rounder in the middle, darker at the flanks
            col = (col.0 * shade, col.1 * shade, col.2 * shade)
            blend(x, y, tone(col), min(1, (wdt - d) * 1.6))
        }}
        // eyes
        let head = spine[min(2, len - 1)]
        for side in [-1.0, 1.0] {
            let ex = head.0 - sin(head.2) * side * thick * 0.55, ey = head.1 + cos(head.2) * side * thick * 0.55
            blend(Int(ex), Int(ey), (20, 20, 24), 0.9)
        }
    }
}
