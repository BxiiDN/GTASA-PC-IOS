import Foundation

struct SaveFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    let size: Int64
    let modified: Date
}

/// Save slots per title. Overwrites keep the previous version as <name>.bak;
/// deleting moves nothing outside the sandbox.
enum SaveStore {
    static func list(_ gameId: String) -> [SaveFile] {
        let dir = Storage.savesDir(gameId)
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                  !u.lastPathComponent.hasPrefix(".") else { return nil }
            return SaveFile(url: u, name: u.lastPathComponent, size: Int64(v.fileSize ?? 0),
                            modified: v.contentModificationDate ?? .distantPast)
        }.sorted { $0.modified > $1.modified }
    }

    static func write(_ gameId: String, name: String, data: Data) throws {
        let dir = try Storage.ensure(Storage.savesDir(gameId))
        let url = dir.appendingPathComponent(name)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            let bak = dir.appendingPathComponent(name + ".bak")
            try? fm.removeItem(at: bak)
            try fm.copyItem(at: url, to: bak)
        }
        try data.write(to: url, options: .atomic)
    }

    static func read(_ gameId: String, name: String) -> Data? {
        try? Data(contentsOf: Storage.savesDir(gameId).appendingPathComponent(name))
    }

    static func delete(_ file: SaveFile) throws {
        try FileManager.default.removeItem(at: file.url)
        logInfo("saves", "deleted \(file.name)")
    }

    static func exportCopy(_ file: SaveFile) throws -> URL {
        let dir = try Storage.ensure(Storage.exportsDir)
        let stamp = Int(Date().timeIntervalSince1970)
        let dst = dir.appendingPathComponent("\(stamp)-\(file.name)")
        try FileManager.default.copyItem(at: file.url, to: dst)
        logInfo("saves", "exported \(file.name) to Documents/Exports")
        return dst
    }

    /// Imports user-chosen save files. Only names matching `pattern` and at
    /// most `maxBytes` are accepted; files are data, never executed.
    static func importFiles(_ gameId: String, urls: [URL], pattern: String, maxBytes: Int64) -> (ok: [String], rejected: [String]) {
        var ok: [String] = [], rejected: [String] = []
        let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let name = u.lastPathComponent
            let range = NSRange(name.startIndex..., in: name)
            guard regex?.firstMatch(in: name, range: range) != nil else { rejected.append("\(name): nama tidak dikenali"); continue }
            guard let d = try? Data(contentsOf: u), Int64(d.count) <= maxBytes, !d.isEmpty else {
                rejected.append("\(name): tidak terbaca atau ukuran tidak wajar"); continue
            }
            do { try write(gameId, name: name, data: d); ok.append(name) } catch { rejected.append("\(name): \(error.localizedDescription)") }
        }
        logInfo("saves", "\(gameId): imported \(ok.count), rejected \(rejected.count)")
        return (ok, rejected)
    }
}
