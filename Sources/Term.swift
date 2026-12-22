import Foundation

// ---------------------------------------------------------------- terminal

nonisolated(unsafe) var quitFlag: sig_atomic_t = 0

final class Terminal {
    private var active = false
    func open() {
        guard Console.rawMode(true) else { return }
        active = true
        write("\u{1b}[?1049h\u{1b}[?25l\u{1b}[?7l\u{1b}[2J")
    }
    func close() {
        guard active else { return }
        write("\u{1b}[0m\u{1b}[?7h\u{1b}[?25h\u{1b}[?1049l")
        Console.rawMode(false)
        active = false
    }
    func keys() -> [UInt8] {
        guard let chunk = Console.readKeys(max: 32) else { return [113] }
        guard !chunk.isEmpty else { return [] }
        if chunk == [27] { return [113] }          // Esc quits
        var out = [UInt8](), i = 0
        while i < chunk.count {                     // arrows arrive as Esc [ C / Esc [ D
            if chunk[i] == 27 {
                if i + 2 < chunk.count, chunk[i + 1] == 91 {
                    if chunk[i + 2] == 67 { out.append(62) } else if chunk[i + 2] == 68 { out.append(60) }
                    i += 3
                } else { i += 1 }
                continue
            }
            out.append(chunk[i]); i += 1
        }
        return out
    }
}

func write(_ s: String) { FileHandle.standardOutput.write(Data(s.utf8)) }

func terminalSize() -> (Int, Int) {
    let size = Console.windowSize()
    return (size.ws_col > 0 ? min(240, Int(size.ws_col)) : 100, size.ws_row > 0 ? min(90, Int(size.ws_row)) : 30)
}

// ---------------------------------------------------------------- place
