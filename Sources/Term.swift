import Foundation

// ---------------------------------------------------------------- terminal

nonisolated(unsafe) var quitFlag: sig_atomic_t = 0

final class Terminal {
    private var saved = termios()
    private var active = false
    func open() {
        guard tcgetattr(STDIN_FILENO, &saved) == 0 else { return }
        var mode = saved
        mode.c_lflag &= ~tcflag_t(ICANON | ECHO)
        tcsetattr(STDIN_FILENO, TCSANOW, &mode)
        active = true
        write("\u{1b}[?1049h\u{1b}[?25l\u{1b}[?7l\u{1b}[2J")
    }
    func close() {
        guard active else { return }
        write("\u{1b}[0m\u{1b}[?7h\u{1b}[?25h\u{1b}[?1049l")
        tcsetattr(STDIN_FILENO, TCSANOW, &saved)
        active = false
    }
    func keys() -> [UInt8] {
        var item = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        guard poll(&item, 1, 0) > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: 32)
        let n = read(STDIN_FILENO, &bytes, bytes.count)
        guard n > 0 else { return [113] }
        let chunk = Array(bytes.prefix(n))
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
    var size = winsize()
    _ = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size)
    return (size.ws_col > 0 ? min(240, Int(size.ws_col)) : 100, size.ws_row > 0 ? min(90, Int(size.ws_row)) : 30)
}

// ---------------------------------------------------------------- place
