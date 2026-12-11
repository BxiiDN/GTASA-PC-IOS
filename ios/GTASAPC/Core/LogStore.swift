import Foundation
import os

/// In-app diagnostic log. Mirrors to os.Logger and to Caches/Logs/session.log.
/// Contains no telemetry; nothing leaves the device unless the user shares it.
final class LogStore: ObservableObject {
    static let shared = LogStore()

    enum Level: String, Codable, CaseIterable { case debug, info, warning, error }

    struct Entry: Identifiable, Codable {
        let id: UUID
        let date: Date
        let level: Level
        let category: String
        let message: String
    }

    @Published private(set) var entries: [Entry] = []
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "GTASAPC", category: "app")
    private let queue = DispatchQueue(label: "logstore")
    private let maxEntries = 2000
    let fileURL: URL

    private init() {
        _ = try? Storage.ensure(Storage.logsDir)
        fileURL = Storage.logsDir.appendingPathComponent("session.log")
        let previous = Storage.logsDir.appendingPathComponent("previous.log")
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: fileURL, to: previous)
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
    }

    func log(_ level: Level, _ category: String, _ message: String) {
        let e = Entry(id: UUID(), date: Date(), level: level, category: category, message: message)
        switch level {
        case .debug: logger.debug("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .info: logger.info("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .warning: logger.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .error: logger.error("[\(category, privacy: .public)] \(message, privacy: .public)")
        }
        let line = "\(ISO8601DateFormatter().string(from: e.date)) \(level.rawValue.uppercased()) [\(category)] \(message)\n"
        queue.async { [fileURL] in
            if let h = try? FileHandle(forWritingTo: fileURL) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            }
        }
        DispatchQueue.main.async {
            self.entries.append(e)
            if self.entries.count > self.maxEntries { self.entries.removeFirst(self.entries.count - self.maxEntries) }
        }
    }

    func clear() {
        entries.removeAll()
        queue.async { [fileURL] in try? Data().write(to: fileURL) }
    }

    /// A shareable copy that includes a diagnostics header.
    func exportFile(header: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GTASAPC-log-\(Int(Date().timeIntervalSince1970)).txt")
        var text = header + "\n\n"
        queue.sync {
            text += (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        }
        do { try text.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
}

func logInfo(_ c: String, _ m: String) { LogStore.shared.log(.info, c, m) }
func logWarn(_ c: String, _ m: String) { LogStore.shared.log(.warning, c, m) }
func logError(_ c: String, _ m: String) { LogStore.shared.log(.error, c, m) }
func logDebug(_ c: String, _ m: String) { LogStore.shared.log(.debug, c, m) }
