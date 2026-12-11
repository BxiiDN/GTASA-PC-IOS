import UIKit
import MetalKit
import SwiftUI

/// Engine module ABI used by the launcher: explicit init(dataRoot, saveRoot),
/// tick, render, pause/resume, save/load and shutdown.
protocol GameModule: AnyObject {
    static var worldSize: CGSize { get }
    init?(dataRoot: URL, saveRoot: URL) throws
    func tick(_ input: InputHub.Snapshot) throws -> UInt32
    func drawList() throws -> [NDQuad]
    func stats() -> NDStats
    func snapshot() throws -> Data
    func restore(_ data: Data) throws
    func reset() throws
    func shutdown()
}

struct ModuleFault: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Neon Drift: the ahead-of-time translated x86 fixture module.
final class NeonDriftModule: GameModule {
    static let worldSize = CGSize(width: Int(ND_WORLD_W), height: Int(ND_WORLD_H))
    private var handle: OpaquePointer?
    private var quadBuf = [NDQuad](repeating: NDQuad(), count: Int(ND_MAX_QUADS))

    required init?(dataRoot: URL, saveRoot: URL) throws {
        let seed = UInt32(truncatingIfNeeded: UInt64(Date().timeIntervalSince1970 * 1000))
        guard let h = nd_module_create(seed) else { throw ModuleFault(message: "Tidak bisa mengalokasikan memori tamu (16 MiB).") }
        handle = h
        if let f = nd_module_fault(h) { throw ModuleFault(message: String(cString: f)) }
    }

    deinit { shutdown() }

    private func check(_ rc: Int32) throws {
        if rc < 0, let h = handle {
            let msg = nd_module_fault(h).map { String(cString: $0) } ?? "guest fault"
            throw ModuleFault(message: msg)
        }
    }

    func tick(_ i: InputHub.Snapshot) throws -> UInt32 {
        var ev: UInt32 = 0
        let buttons: UInt32 = (i.fire ? 1 : 0) | (i.restart ? 2 : 0)
        try check(nd_module_tick(handle, Int32(i.stickX * 127), Int32(i.stickY * 127), buttons, &ev))
        return ev
    }

    func drawList() throws -> [NDQuad] {
        let n = quadBuf.withUnsafeMutableBufferPointer { nd_module_render(handle, $0.baseAddress, Int32($0.count)) }
        try check(n)
        return Array(quadBuf.prefix(Int(n)))
    }

    func stats() -> NDStats {
        var s = NDStats()
        _ = nd_module_stats(handle, &s)
        return s
    }

    func snapshot() throws -> Data {
        let size = nd_module_state_size(handle)
        var data = Data(count: Int(size))
        var written: UInt32 = 0
        let rc = data.withUnsafeMutableBytes { nd_module_save(handle, $0.baseAddress, size, &written) }
        try check(rc)
        return data
    }

    func restore(_ data: Data) throws {
        let rc = data.withUnsafeBytes { nd_module_load(handle, $0.baseAddress, UInt32(data.count)) }
        try check(rc)
    }

    func reset() throws {
        try check(nd_module_reset(handle, UInt32.random(in: 1...UInt32.max)))
    }

    func shutdown() {
        if let h = handle { nd_module_destroy(h) }
        handle = nil
    }
}

/// Runs one module inside an MTKView: fixed 60 Hz simulation, render at the
/// chosen frame cap, audio from event bits, input from InputHub.
final class GameSession: NSObject, ObservableObject, MTKViewDelegate {
    let entry: GameEntry
    let input = InputHub()
    let stats = FrameStats()
    @Published var paused = false
    @Published var hud = NDStats()
    @Published var fault: String?
    @Published var perfLine = ""
    @Published var debugLine = ""

    private var module: GameModule?
    private var renderer: Renderer?
    private let audio = AudioEngine()
    private var accumulator: Double = 0
    private var ticks = 0
    private var lastTime: CFTimeInterval = 0
    private var startTime = CACurrentMediaTime()
    private var lastHud: CFTimeInterval = 0
    private var lastQuads: [NDQuad] = []
    private let settings = AppSettings.shared
    private weak var view: MTKView?
    static let tickRate = 60.0

    init(entry: GameEntry) {
        self.entry = entry
        super.init()
        do {
            switch entry.engine {
            case .neonDrift:
                module = try NeonDriftModule(dataRoot: Storage.dataDir(entry.id), saveRoot: Storage.savesDir(entry.id))
            case .none:
                fault = "Tidak ada modul native untuk judul ini di build ini."
            }
        } catch {
            fault = error.localizedDescription
            logError("engine", "\(entry.id) init: \(error.localizedDescription)")
        }
        audio.volume = Float(settings.volume)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(memoryWarning), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        nc.addObserver(self, selector: #selector(thermalChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        logInfo("engine", "session start \(entry.id)")
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func willResignActive() { setPaused(true, reason: "app inactive") }
    @objc private func didEnterBackground() { audio.pause(); autosave() }
    @objc private func memoryWarning() {
        logWarn("engine", "memory warning; footprint \(ByteCountFormatter.string(Diagnostics.footprintBytes))")
    }
    @objc private func thermalChanged() { logInfo("engine", "thermal state: \(Diagnostics.thermal)") }

    func attach(_ v: MTKView) {
        view = v
        v.device = v.device ?? MTLCreateSystemDefaultDevice()
        renderer = Renderer(view: v)
        if renderer == nil { fault = "Metal tidak tersedia di perangkat ini." }
        v.delegate = self
        v.autoResizeDrawable = false
        applySettings()
        audio.start()
    }

    func applySettings() {
        guard let v = view else { return }
        if v.preferredFramesPerSecond != settings.frameCap.rawValue {
            v.preferredFramesPerSecond = settings.frameCap.rawValue
        }
        var screenScale = v.window?.screen.nativeScale ?? v.traitCollection.displayScale
        if !screenScale.isFinite || screenScale <= 0 { screenScale = 2 }
        let scale = screenScale * CGFloat(max(0.5, min(1.0, settings.resolutionScale)))
        let w = v.bounds.width * scale, h = v.bounds.height * scale
        guard w.isFinite, h.isFinite, w >= 1, h >= 1 else { return }
        let size = CGSize(width: min(8192, w.rounded()), height: min(8192, h.rounded()))
        if v.drawableSize != size {
            v.drawableSize = size
            logDebug("gpu", "drawable \(Int(size.width))x\(Int(size.height)) (scale \(screenScale))")
        }
        audio.volume = Float(settings.volume)
    }

    func setPaused(_ p: Bool, reason: String) {
        guard paused != p else { return }
        paused = p
        view?.isPaused = false   // keep drawing the last frame while paused
        if p { audio.pause() } else { audio.start(); lastTime = 0 }
        logDebug("engine", p ? "paused (\(reason))" : "resumed")
    }

    // MARK: saves
    func save(slot: Int) {
        guard let m = module else { return }
        do {
            let data = try m.snapshot()
            try SaveStore.write(entry.id, name: "slot\(slot).ndsave", data: data)
            logInfo("saves", "slot \(slot) saved (\(data.count) bytes)")
        } catch { report(error, "save") }
    }

    func load(slot: Int) -> Bool {
        guard let m = module, let data = SaveStore.read(entry.id, name: "slot\(slot).ndsave") else { return false }
        do { try m.restore(data); logInfo("saves", "slot \(slot) loaded"); return true } catch { report(error, "load"); return false }
    }

    func autosave() {
        guard settings.autosaveOnExit, fault == nil else { return }
        save(slot: 0)
    }

    func restart() {
        do { try module?.reset() } catch { report(error, "reset") }
    }

    func end() {
        autosave()
        audio.stop()
        module?.shutdown()
        module = nil
        view?.isPaused = true
        view?.delegate = nil
        let s = stats.snapshot()
        logInfo("engine", String(format: "session end: %d frames, p50 %.2f ms, p95 %.2f ms, p99 %.2f ms, faults %d",
                                 s.frames, s.p50, s.p95, s.p99, stats.faults))
    }

    private func report(_ error: Error, _ what: String) {
        let msg = error.localizedDescription
        stats.noteFault()
        logError("engine", "\(what): \(msg)")
        DispatchQueue.main.async { self.fault = msg; self.paused = true }
    }

    // MARK: MTKViewDelegate
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        applySettings()
        let now = CACurrentMediaTime()
        stats.mark(now)
        let snapshot = input.poll()
        if snapshot.pausePressed { setPaused(!paused, reason: "controller") }
        if let m = module, fault == nil, !paused {
            let dt = lastTime == 0 ? 1 / GameSession.tickRate : min(0.25, now - lastTime)
            accumulator += dt
            var steps = 0
            do {
                while accumulator >= 1 / GameSession.tickRate && steps < 4 {
                    let ev = try m.tick(snapshot)
                    if ev != 0 {
                        audio.play(events: ev)
                        if settings.haptics && ev & 4 != 0 {
                            DispatchQueue.main.async { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
                        }
                    }
                    accumulator -= 1 / GameSession.tickRate
                    ticks += 1
                    steps += 1
                }
                if steps == 4 { accumulator = 0 }
                lastQuads = try m.drawList()
            } catch { report(error, "tick") }
        }
        lastTime = paused ? 0 : now
        lastQuads.withUnsafeBufferPointer {
            renderer?.draw(in: view, quads: $0, world: NeonDriftModule.worldSize,
                           integerScaling: settings.integerScaling, time: Float(now - startTime))
        }
        if now - lastHud > 0.25 {
            lastHud = now
            let s = stats.snapshot()
            let gpu = renderer?.gpuTimeMs ?? 0
            let line = String(format: "%.0f FPS · p95 %.1f ms · GPU %.1f ms · %@", s.fps, s.p95, gpu, Diagnostics.thermal)
            let debug = String(format: "drawable %.0fx%.0f · bounds %.0fx%.0f · quads %d · ticks %d · pad %@",
                               view.drawableSize.width, view.drawableSize.height, view.bounds.width, view.bounds.height,
                               lastQuads.count, ticks, input.controllerName ?? "none")
            let h = module?.stats() ?? NDStats()
            DispatchQueue.main.async {
                self.perfLine = line
                self.debugLine = debug
                self.hud = h
            }
        }
    }
}
