import Foundation

/// Per-title port status. Mirrors the milestones in recomp/STATE.md; a title
/// only becomes playable when a translated module is linked into this build.
enum PortStatus: String, Codable {
    case notStarted, audited, aotPartial, builtUnsigned, firstFrame, menu, gameplay, saveLoadVerified

    var label: String {
        switch self {
        case .notStarted: return "Belum dimulai"
        case .audited: return "Diaudit"
        case .aotPartial: return "AOT sebagian"
        case .builtUnsigned: return "Build tanpa tanda tangan"
        case .firstFrame: return "Frame pertama"
        case .menu: return "Menu"
        case .gameplay: return "Gameplay"
        case .saveLoadVerified: return "Simpan/muat terverifikasi"
        }
    }
}

enum EngineKind {
    case neonDrift
}

struct DataRequirement {
    let specResource: String   // bundled JSON spec (file names, excluded extensions, limits)
}

struct GameEntry: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let platformTag: String
    let symbol: String
    let status: PortStatus
    /// Linked native module; nil means nothing for this title is compiled into the app.
    let engine: EngineKind?
    let data: DataRequirement?
    let isFixture: Bool
    let blocker: String?
    let notes: [String]

    static func == (a: GameEntry, b: GameEntry) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Compile-time registry. No plugins, no downloaded modules: adding a title
/// means adding its translated module to the target and rebuilding the IPA.
enum Registry {
    static let gtasa = GameEntry(
        id: "gtasa-pc",
        title: "Grand Theft Auto: San Andreas",
        subtitle: "PC (Windows, x86) · v1.0 dibutuhkan untuk audit",
        platformTag: "PC",
        symbol: "car.side",
        status: .notStarted,
        engine: nil,
        data: DataRequirement(specResource: "gtasa_data"),
        isFixture: false,
        blocker: "Belum ada modul hasil terjemahan gta_sa.exe di build ini. Data game bisa diimpor dan diperiksa, tetapi tombol Main tetap nonaktif sampai port ARM64 benar-benar bisa masuk gameplay di iPhone.",
        notes: [
            "gta_sa.exe adalah x86 32-bit dengan Direct3D 9 (RenderWare), DirectSound/EAX, DirectInput dan kode x87/SSE. Lifter saat ini belum mendukung FPU/SSE maupun target panggilan tak langsung (vtable).",
            "File .exe/.dll/.asi tidak pernah diimpor ke perangkat. Audit gta_sa.exe dilakukan di komputer build dengan tools/gtasa/check_install.py.",
            "Status kompatibilitas lengkap ada di recomp/COMPATIBILITY-GTASA.md di repository."
        ]
    )

    static let neonDrift = GameEntry(
        id: "neondrift-fixture",
        title: "Neon Drift",
        subtitle: "Fixture pipeline · x86 PE → AOT C → ARM64",
        platformTag: "Fixture",
        symbol: "scope",
        status: .builtUnsigned,
        engine: .neonDrift,
        data: nil,
        isFixture: true,
        blocker: nil,
        notes: [
            "Game kecil orisinal yang dikompilasi menjadi DLL Windows 32-bit, lalu diterjemahkan ahead-of-time oleh x86lift dan dikompilasi Apple clang untuk arm64.",
            "Dipakai untuk menguji jalur lengkap: lifter, runtime memori tamu, Metal, audio, sentuh, gamepad dan simpanan. Ini bukan kode GTA.",
            "Terjemahan diverifikasi di host dengan diff test (100.000 tick identik dengan build native). Hasil di iPhone fisik belum tercatat; catat di Diagnostik setelah dicoba."
        ]
    )

    static let all: [GameEntry] = [gtasa, neonDrift]
}
