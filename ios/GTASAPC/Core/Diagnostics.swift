import Foundation
import Metal
import os
import UIKit

/// Facts about this device and build, gathered on demand for the
/// Diagnostics screen and the header of exported logs.
enum Diagnostics {
    static var modelIdentifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    static var gitCommit: String {
        Bundle.main.infoDictionary?["RXGitCommit"] as? String ?? "unknown"
    }

    static var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "normal"
        case .fair: return "hangat"
        case .serious: return "panas"
        case .critical: return "kritis"
        @unknown default: return "?"
        }
    }

    /// Resident footprint of this process (what jetsam measures).
    static var footprintBytes: Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Int64(info.phys_footprint) : -1
    }

    static var availableMemoryBytes: Int64 { Int64(os_proc_available_memory()) }

    static var metal: [String: String] {
        guard let d = MTLCreateSystemDefaultDevice() else { return ["GPU": "Metal tidak tersedia"] }
        var out = ["GPU": d.name]
        let families: [(MTLGPUFamily, String)] = [(.apple9, "Apple9"), (.apple8, "Apple8"), (.apple7, "Apple7"), (.apple6, "Apple6")]
        out["Keluarga GPU"] = families.first { d.supportsFamily($0.0) }?.1 ?? "di bawah Apple6"
        out["Working set"] = ByteCountFormatter.string(Int64(d.recommendedMaxWorkingSetSize))
        return out
    }

    static func summaryLines() -> [(String, String)] {
        var rows: [(String, String)] = [
            ("Aplikasi", appVersion),
            ("Commit", gitCommit),
            ("Perangkat", "\(UIDevice.current.model) · \(modelIdentifier)"),
            ("Sistem", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"),
            ("CPU", "\(ProcessInfo.processInfo.activeProcessorCount) core · arm64"),
            ("RAM fisik", ByteCountFormatter.string(Int64(ProcessInfo.processInfo.physicalMemory))),
            ("Memori dipakai", ByteCountFormatter.string(footprintBytes)),
            ("Memori tersisa (batas proses)", ByteCountFormatter.string(availableMemoryBytes)),
            ("Suhu", thermal),
            ("Mode hemat daya", ProcessInfo.processInfo.isLowPowerModeEnabled ? "aktif" : "nonaktif"),
            ("Ruang kosong", ByteCountFormatter.string(Storage.freeBytes())),
            ("Modul terjemahan", String(cString: nd_module_build_info())),
        ]
        rows += metal.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        return rows
    }

    static func header() -> String {
        summaryLines().map { "\($0.0): \($0.1)" }.joined(separator: "\n")
    }
}
