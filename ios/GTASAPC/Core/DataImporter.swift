import Foundation

/// Bundled description of the data a title expects (see tools/gtasa/gtasa_data.json).
struct ImportProgress: Sendable {
    let fraction: Double   // < 0 means verifying
    let detail: String
}

struct DataSpec: Decodable, Sendable {
    let id: String
    let title: String
    let note: String
    let required_files: [String]
    let required_dirs: [String]
    let excluded_extensions: [String]
    let max_total_bytes: Int64
    let max_files: Int

    static func load(_ resource: String) -> DataSpec? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DataSpec.self, from: data)
    }
}

enum ImportError: LocalizedError {
    case noAccess, notAFolder, symlink(String), unsafePath(String), missing([String])
    case tooLarge(Int64), tooManyFiles(Int), noSpace(need: Int64, free: Int64), cancelled, io(String)

    var errorDescription: String? {
        switch self {
        case .noAccess: return "Folder tidak bisa dibuka. Pilih ulang folder lewat Files."
        case .notAFolder: return "Yang dipilih bukan folder."
        case .symlink(let p): return "Ditolak: \(p) adalah symlink."
        case .unsafePath(let p): return "Ditolak: jalur tidak aman (\(p))."
        case .missing(let m): return "File wajib tidak ditemukan: " + m.prefix(6).joined(separator: ", ") + (m.count > 6 ? " …" : "")
        case .tooLarge(let b): return "Ukuran data \(ByteCountFormatter.string(b)) melebihi batas."
        case .tooManyFiles(let n): return "Terlalu banyak file (\(n))."
        case .noSpace(let need, let free): return "Ruang kosong kurang: butuh \(ByteCountFormatter.string(need)), tersedia \(ByteCountFormatter.string(free))."
        case .cancelled: return "Impor dibatalkan. Data lama tidak diubah."
        case .io(let s): return s
        }
    }
}

/// Imports a user-picked folder into the app sandbox. Data only: executables
/// and scripts are skipped and listed; nothing imported is ever executed.
/// Copies into a staging folder and only replaces the active data when the
/// whole copy succeeded.
@MainActor
final class ImportJob: ObservableObject {
    enum Phase: Equatable { case idle, scanning, copying, finishing, done, failed(String) }

    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var detail: String = ""
    private var task: Task<Void, Never>?

    let gameId: String
    let spec: DataSpec

    init(gameId: String, spec: DataSpec) {
        self.gameId = gameId
        self.spec = spec
    }

    var isRunning: Bool { [.scanning, .copying, .finishing].contains(phase) }

    func cancel() { work?.cancel() }

    private var work: Task<Result<InstallRecord, Error>, Never>?

    func start(folder: URL, completion: @escaping (Bool) -> Void) {
        guard !isRunning else { return }
        phase = .scanning; progress = 0; detail = "Memindai \(folder.lastPathComponent)…"
        let gameId = self.gameId, spec = self.spec
        let (stream, sink) = AsyncStream.makeStream(of: ImportProgress.self, bufferingPolicy: .bufferingNewest(1))
        let work = Task.detached(priority: .userInitiated) { () -> Result<InstallRecord, Error> in
            defer { sink.finish() }
            return Result { try ImportJob.run(folder: folder, gameId: gameId, spec: spec) { p, d in
                sink.yield(ImportProgress(fraction: p, detail: d))
            } }
        }
        self.work = work
        task = Task { [weak self] in
            for await p in stream {
                guard let self else { break }
                self.phase = p.fraction < 0 ? .finishing : .copying
                if p.fraction >= 0 { self.progress = p.fraction }
                self.detail = p.detail
            }
            let result = await work.value
            guard let self else { return }
            switch result {
            case .success(let rec):
                self.phase = .done
                self.progress = 1
                self.detail = "\(rec.files) file, \(ByteCountFormatter.string(rec.bytes))" +
                    (rec.skippedExecutables.isEmpty ? "" : " · \(rec.skippedExecutables.count) file executable dilewati")
                logInfo("import", "\(gameId): imported \(rec.files) files (\(rec.bytes) bytes), skipped \(rec.skippedExecutables.count) executables")
                completion(true)
            case .failure(let e):
                let msg = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
                self.phase = .failed(msg)
                logError("import", "\(gameId): \(msg)")
                completion(false)
            }
        }
    }

    nonisolated static func run(folder: URL, gameId: String, spec: DataSpec,
                                report: @escaping @Sendable (Double, String) -> Void) throws -> InstallRecord {
        let fm = FileManager.default
        guard folder.startAccessingSecurityScopedResource() else { throw ImportError.noAccess }
        defer { folder.stopAccessingSecurityScopedResource() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw ImportError.notAFolder }

        // 1. scan (no copying yet)
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey]
        guard let e = fm.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]) else {
            throw ImportError.noAccess
        }
        let excluded = Set(spec.excluded_extensions.map { $0.lowercased() })
        let rootPath = folder.standardizedFileURL.path
        var files: [(src: URL, rel: String, size: Int64)] = []
        var dirs = Set<String>()
        var skipped: [String] = []
        var total: Int64 = 0
        for case let url as URL in e {
            if Task.isCancelled { throw ImportError.cancelled }
            let v = try url.resourceValues(forKeys: Set(keys))
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(rootPath) else { throw ImportError.unsafePath(url.lastPathComponent) }
            let rel = String(full.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if rel.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) { throw ImportError.unsafePath(rel) }
            if v.isSymbolicLink == true { throw ImportError.symlink(rel) }
            if v.isDirectory == true { dirs.insert(rel.lowercased()); continue }
            guard v.isRegularFile == true else { continue }
            if rel.hasPrefix(".") || url.lastPathComponent.hasPrefix(".") { continue }
            if excluded.contains("." + url.pathExtension.lowercased()) { skipped.append(rel); continue }
            let size = Int64(v.fileSize ?? 0)
            files.append((url, rel.lowercased(), size))
            total += size
            if files.count > spec.max_files { throw ImportError.tooManyFiles(files.count) }
        }
        let present = Set(files.map { $0.rel })
        var missing = spec.required_files.filter { !present.contains($0.lowercased()) }
        missing += spec.required_dirs.filter { !dirs.contains($0.lowercased()) }.map { $0 + "/" }
        if !missing.isEmpty { throw ImportError.missing(missing) }
        if total > spec.max_total_bytes { throw ImportError.tooLarge(total) }
        let free = Storage.freeBytes()
        let need = total + 256 * 1024 * 1024
        if free > 0 && free < need { throw ImportError.noSpace(need: need, free: free) }

        // 2. copy into staging
        let staging = Storage.stagingDir(gameId)
        try? fm.removeItem(at: staging)
        try Storage.ensure(staging)
        var copied: Int64 = 0
        let coordinator = NSFileCoordinator()
        for (i, f) in files.enumerated() {
            if Task.isCancelled { try? fm.removeItem(at: staging); throw ImportError.cancelled }
            let dst = staging.appendingPathComponent(f.rel)
            guard dst.standardizedFileURL.path.hasPrefix(staging.standardizedFileURL.path) else { throw ImportError.unsafePath(f.rel) }
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            var coordErr: NSError?
            var copyErr: Error?
            coordinator.coordinate(readingItemAt: f.src, options: [.withoutChanges], error: &coordErr) { src in
                do { try fm.copyItem(at: src, to: dst) } catch { copyErr = error }
            }
            if let err = copyErr ?? coordErr {
                try? fm.removeItem(at: staging)
                throw ImportError.io("Gagal menyalin \(f.rel): \(err.localizedDescription)")
            }
            copied += f.size
            if i % 8 == 0 || i == files.count - 1 {
                report(total > 0 ? Double(copied) / Double(total) : 1, "\(i + 1)/\(files.count) · \(f.rel)")
            }
        }

        // 3. verify sizes, then activate atomically-ish (old data kept until the swap)
        report(-1, "Memverifikasi…")
        let check = Storage.directorySize(staging)
        guard check.files == files.count, check.bytes == total else {
            try? fm.removeItem(at: staging)
            throw ImportError.io("Verifikasi gagal: \(check.files)/\(files.count) file, \(check.bytes)/\(total) byte.")
        }
        let data = Storage.dataDir(gameId)
        let old = Storage.gameRoot(gameId).appendingPathComponent(".old-data")
        try? fm.removeItem(at: old)
        if fm.fileExists(atPath: data.path) { try fm.moveItem(at: data, to: old) }
        do {
            try fm.moveItem(at: staging, to: data)
        } catch {
            if fm.fileExists(atPath: old.path) { try? fm.moveItem(at: old, to: data) }
            throw ImportError.io("Gagal mengaktifkan data: \(error.localizedDescription)")
        }
        try? fm.removeItem(at: old)
        let rec = InstallRecord(importedAt: Date(), sourceName: folder.lastPathComponent, files: files.count,
                                bytes: total, skippedExecutables: skipped, specId: spec.id)
        let enc = JSONEncoder(); enc.outputFormatting = .prettyPrinted; enc.dateEncodingStrategy = .iso8601
        try enc.encode(rec).write(to: Storage.installRecord(gameId), options: .atomic)
        return rec
    }

    static func installed(_ gameId: String) -> InstallRecord? {
        guard let d = try? Data(contentsOf: Storage.installRecord(gameId)) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(InstallRecord.self, from: d)
    }

    static func remove(_ gameId: String) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: Storage.installRecord(gameId))
        if fm.fileExists(atPath: Storage.dataDir(gameId).path) { try fm.removeItem(at: Storage.dataDir(gameId)) }
        logInfo("import", "\(gameId): data removed (saves kept)")
    }
}
