import Foundation

/// Sammelt die Ausgabe des onvif-server-Prozesses und App-Meldungen: Ringpuffer fürs
/// Protokollfenster plus Logdatei unter `~/Library/Logs/CameraBridge`.
@MainActor
final class LogStore: ObservableObject {
    @Published private(set) var lines: [String] = []
    private let capacity = 4000
    private let fileHandle: FileHandle?
    let logFileURL: URL

    init() {
        try? FileManager.default.createDirectory(at: Paths.logsDir, withIntermediateDirectories: true)
        logFileURL = Paths.logsDir.appendingPathComponent("camera-bridge.log")
        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: logFileURL)
        _ = try? fileHandle?.seekToEnd()
    }

    deinit { try? fileHandle?.close() }

    func append(_ chunk: String) {
        for line in chunk.split(separator: "\n", omittingEmptySubsequences: true) {
            lines.append(String(line))
        }
        if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
        if let data = chunk.data(using: .utf8) { try? fileHandle?.write(contentsOf: data) }
    }

    func appendSystem(_ message: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        append("\(f.string(from: Date())) [CameraBridge] \(message)\n")
    }

    func clear() { lines.removeAll() }
}
