import Foundation

/// Sandbox layout:
///   Application Support/Games/<id>/data    imported game data (read-only to engines)
///   Application Support/Games/<id>/saves   save slots
///   Caches/<id>                            regenerable caches
///   Caches/Logs                            diagnostic logs
///   Documents/Exports                      files the user chose to export
enum Storage {
    static let fm = FileManager.default

    static var appSupport: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    static var caches: URL { fm.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static var documents: URL { fm.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static func gameRoot(_ id: String) -> URL { appSupport.appendingPathComponent("Games/\(id)", isDirectory: true) }
    static func dataDir(_ id: String) -> URL { gameRoot(id).appendingPathComponent("data", isDirectory: true) }
    static func savesDir(_ id: String) -> URL { gameRoot(id).appendingPathComponent("saves", isDirectory: true) }
    static func stagingDir(_ id: String) -> URL { gameRoot(id).appendingPathComponent(".staging", isDirectory: true) }
    static func installRecord(_ id: String) -> URL { gameRoot(id).appendingPathComponent("install.json") }
    static var logsDir: URL { caches.appendingPathComponent("Logs", isDirectory: true) }
    static var exportsDir: URL { documents.appendingPathComponent("Exports", isDirectory: true) }

    @discardableResult
    static func ensure(_ url: URL) throws -> URL {
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = url.path.contains("/Caches/")
        try? u.setResourceValues(values)
        return url
    }

    static func freeBytes() -> Int64 {
        let values = try? appSupport.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static func directorySize(_ url: URL) -> (bytes: Int64, files: Int) {
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return (0, 0) }
        var total: Int64 = 0, n = 0
        for case let f as URL in e {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0); n += 1 }
        }
        return (total, n)
    }
}

struct InstallRecord: Codable, Sendable {
    var importedAt: Date
    var sourceName: String
    var files: Int
    var bytes: Int64
    var skippedExecutables: [String]
    var specId: String
}

extension ByteCountFormatter {
    static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
