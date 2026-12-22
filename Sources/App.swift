import Foundation
import IOKit

// How long since you last touched the keyboard or mouse, anywhere on the Mac.
// (No keys are read; macOS reports only the time since the last event.)
private func idleSeconds() -> Double? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? NSNumber else { return nil }
    return value.doubleValue / 1_000_000_000
}

// Keys and mouse clicks from the terminal. Clicks arrive as ESC [ < b ; x ; y M (SGR mouse reporting).
private enum Input { case key(UInt8), click(Int, Int) }
private func readInput() -> [Input] {
    var item = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    guard poll(&item, 1, 0) > 0 else { return [] }
    var bytes = [UInt8](repeating: 0, count: 256)
    let n = read(STDIN_FILENO, &bytes, bytes.count)
    guard n > 0 else { return [.key(113)] }
    let chunk = Array(bytes.prefix(n))
    if chunk == [27] { return [.key(113)] }
    var out: [Input] = [], i = 0
    while i < chunk.count {
        if chunk[i] == 27, i + 2 < chunk.count, chunk[i + 1] == 91, chunk[i + 2] == 60 { // ESC [ <
            var j = i + 3, fields: [Int] = [], cur = 0
            while j < chunk.count, chunk[j] != 77, chunk[j] != 109 {
                if chunk[j] == 59 { fields.append(cur); cur = 0 } else if chunk[j] >= 48 && chunk[j] <= 57 { cur = cur * 10 + Int(chunk[j] - 48) }
                j += 1
            }
            fields.append(cur)
            if j < chunk.count, chunk[j] == 77, fields.count == 3, fields[0] & 3 == 0, fields[0] & 32 == 0 { out.append(.click(fields[1] - 1, fields[2] - 1)) }
            i = j + 1; continue
        }
        if chunk[i] == 27 { i += 1; while i < chunk.count, !(64...126).contains(chunk[i]) { i += 1 }; i += 1; continue }
        out.append(.key(chunk[i])); i += 1
    }
    return out
}

private func age(_ hatched: Double, now: Double) -> String {
    let d = Int((now - hatched) / 86400)
    return d < 1 ? "new" : d < 14 ? "\(d) day\(d == 1 ? "" : "s")" : "\(d / 7) weeks"
}

private func frame(_ pond: Pond, w: Int, h: Int, now: Double, night: Bool, mood: Double, live: Bool, note: String?) -> String {
    var c = Canvas(w, h)
    pond.draw(into: &c, rows: h - 1, now: now, night: night)
    let words = mood < 0.15 ? "the pond is still" : mood < 0.45 ? "the fish are restless" : mood < 0.75 ? "the fish are skittish" : "your busy hands scatter the fish"
    let names = pond.fish.prefix(4).map { "\($0.record.variety.japanese) \($0.record.variety.rawValue) \(age($0.record.hatched, now: now))" }
    var status = "鯉 koi · \(pond.fish.count) fish · \(words)"
    if let note, live { status += "   " + note } else if Canvas.width(status) + 40 < w { status += "   " + names.joined(separator: " · ") }
    for x in 0..<w { c.paint(x, h - 1, 16); c.put(x, h - 1, " ", 250) }
    c.text(1, h - 1, String(status.prefix(w - 2)), 250)
    if live {
        let keys = "f feed · click the water · q quit"
        if Canvas.width(status) + keys.count + 4 < w { c.text(w - keys.count - 2, h - 1, keys, 240) }
    }
    return c.render(color: true)
}

@main struct Koi {
    static let usage = """
    koi: a koi pond in your terminal. The fish are calm when you are.

      koi              Open the pond (f feed, click the water, q quit)
      koi --once       Print the pond once and exit
      koi --release    Let the fish go and start a new pond
    """

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.contains("--help") || args.contains("-h") { print(usage); return }
        if args == ["--release"] {
            try? FileManager.default.removeItem(at: PondRecord.file)
            print("The fish swim off. A new pond starts next time."); return
        }
        var record = PondRecord.load()
        let now0 = Date().timeIntervalSince1970
        var hatched = record.hatchIfDue(now: now0)
        record.visits += 1
        record.save()
        let hour = Calendar.current.component(.hour, from: Date())
        let night = hour < 6 || hour >= 19
        let env = ProcessInfo.processInfo.environment
        let tty = isatty(STDOUT_FILENO) == 1

        if args.contains("--once") || !tty || isatty(STDIN_FILENO) != 1 {
            var (w, h) = tty ? terminalSize() : (100, 30)
            if let c = env["COLUMNS"].flatMap(Int.init), let l = env["LINES"].flatMap(Int.init) { (w, h) = (c, l) }
            let pond = Pond(w: w, h: (h - 2) * 2, record: record)
            for _ in 0..<600 { pond.step(dt: 0.05, now: now0) } // let them settle into swimming
            var t = now0
            for _ in 0..<40 { t += 0.05; pond.step(dt: 0.05, now: t) }
            pond.ripples.removeAll()
            print(frame(pond, w: w, h: h - 1, now: t, night: env["KOI_NIGHT"] != nil || night, mood: 0, live: false, note: nil))
            return
        }

        signal(SIGINT) { _ in quitFlag = 1 }
        signal(SIGTERM) { _ in quitFlag = 1 }
        signal(SIGHUP) { _ in quitFlag = 1 }
        let terminal = Terminal()
        terminal.open()
        write("\u{1b}[?1000h\u{1b}[?1006h") // report clicks
        defer { write("\u{1b}[?1000l\u{1b}[?1006l"); terminal.close() }
        var size = terminalSize()
        let pond = Pond(w: size.0, h: (size.1 - 1) * 2, record: record)
        var last = Date().timeIntervalSince1970, lastIdle = idleSeconds() ?? 0, lastSave = last
        var activity: [Bool] = []           // was there input in each recent sample?
        var note: String? = hatched.map { "a new \($0.rawValue) has hatched" }, noteUntil = last + 6
        while quitFlag == 0 {
            let now = Date().timeIntervalSince1970, dt = min(0.2, now - last)
            last = now
            for input in readInput() {
                switch input {
                case .key(113), .key(81), .key(3): quitFlag = 1
                case .key(102), .key(70): pond.feed(now: now); note = "you scatter some food"; noteUntil = now + 3
                case .click(let x, let y): pond.touch(x: Double(x), y: Double(y * 2 + 1), now: now)
                default: break
                }
            }
            // how busy are your hands? the share of recent samples with fresh input
            if let idle = idleSeconds() {
                activity.append(idle < lastIdle || idle < 0.07)
                lastIdle = idle
            }
            if activity.count > 45 { activity.removeFirst(activity.count - 45) }
            let busy = Double(activity.filter { $0 }.count) / Double(max(1, activity.count))
            let target = max(0, min(1, (busy - 0.35) / 0.45))
            pond.startle += (target - pond.startle) * min(1, dt * (target > pond.startle ? 3 : 0.5)) // quick to scare, slow to settle
            let s = terminalSize()
            if s != size { pond.resize(w: s.0, h: (s.1 - 1) * 2); size = s; write("\u{1b}[2J") }
            pond.step(dt: dt, now: now)
            if now > noteUntil { note = nil }
            if now - lastSave > 60 { pond.record.save(); lastSave = now }
            if let v = pond.record.hatchIfDue(now: now) { pond.add(pond.record.fish.last!); note = "a new \(v.rawValue) has hatched"; noteUntil = now + 6; hatched = v }
            write("\u{1b}[H" + frame(pond, w: s.0, h: s.1, now: now, night: night, mood: pond.startle, live: true, note: note))
            usleep(60_000)
        }
        pond.record.save()
    }
}
