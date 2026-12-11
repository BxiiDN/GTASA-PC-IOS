import AVFoundation
import os

/// Small real-time synthesizer driven by engine event bits. AVAudioEngine +
/// AVAudioSourceNode; handles interruptions, route changes and background.
final class AudioEngine {
    private struct Voice {
        var phase: Float = 0
        var freq: Float = 440
        var sweep: Float = 1      // per-sample frequency multiplier
        var amp: Float = 0
        var decay: Float = 0.9995
        var noise = false
    }

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let lock = OSAllocatedUnfairLock(initialState: [Voice]())
    private var rng: UInt32 = 0x1234567
    private var sampleRate: Float = 48000
    private var observers: [NSObjectProtocol] = []
    private(set) var running = false
    var volume: Float = 0.8 { didSet { engine.mainMixerNode.outputVolume = volume } }

    init() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        } catch {
            logWarn("audio", "session category: \(error.localizedDescription)")
        }
        let format = engine.outputNode.inputFormat(forBus: 0)
        sampleRate = Float(format.sampleRate > 0 ? format.sampleRate : 48000)
        let mono = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1)!
        let node = AVAudioSourceNode(format: mono) { [weak self] _, _, frameCount, abl -> OSStatus in
            guard let self else { return noErr }
            let buf = UnsafeMutableAudioBufferListPointer(abl)
            guard let out = buf[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            self.render(out, Int(frameCount))
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: mono)

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            logInfo("audio", "interruption \(type == .began ? "began" : "ended")")
            if type == .ended { self?.start() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] _ in
            logInfo("audio", "route changed: \(session.currentRoute.outputs.map(\.portName).joined(separator: ", "))")
            if self?.running == true && self?.engine.isRunning == false { self?.start() }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            logInfo("audio", "engine configuration changed; restarting")
            if self?.running == true { self?.start() }
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        engine.stop()
    }

    func start() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            running = true
        } catch {
            logError("audio", "start failed: \(error.localizedDescription)")
        }
    }

    func pause() {
        engine.pause()
        running = false
    }

    func stop() {
        engine.stop()
        running = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Event bits from the Neon Drift module: 1 shot, 2 hit, 4 crash, 8 game over.
    func play(events: UInt32) {
        guard events != 0 else { return }
        var add: [Voice] = []
        let sr = sampleRate
        if events & 1 != 0 { add.append(Voice(freq: 1320, sweep: pow(0.5, 1 / (0.08 * sr)), amp: 0.18, decay: pow(0.001, 1 / (0.09 * sr)))) }
        if events & 2 != 0 { add.append(Voice(freq: 0, amp: 0.30, decay: pow(0.001, 1 / (0.18 * sr)), noise: true)) }
        if events & 4 != 0 { add.append(Voice(freq: 180, sweep: pow(0.4, 1 / (0.35 * sr)), amp: 0.40, decay: pow(0.001, 1 / (0.4 * sr)))) }
        if events & 8 != 0 { add.append(Voice(freq: 520, sweep: pow(0.25, 1 / (1.2 * sr)), amp: 0.30, decay: pow(0.001, 1 / (1.3 * sr)))) }
        lock.withLock { voices in
            voices.append(contentsOf: add)
            if voices.count > 16 { voices.removeFirst(voices.count - 16) }
        }
    }

    private func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n { out[i] = 0 }
        let sr = sampleRate
        lock.withLock { voices in
            for v in voices.indices {
                var voice = voices[v]
                for i in 0..<n {
                    let s: Float
                    if voice.noise {
                        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
                        s = Float(Int32(bitPattern: rng)) / Float(Int32.max)
                    } else {
                        s = voice.phase < 0.5 ? 1 : -1   // square wave
                        voice.phase += voice.freq / sr
                        if voice.phase >= 1 { voice.phase -= 1 }
                        voice.freq *= voice.sweep
                    }
                    out[i] += s * voice.amp
                    voice.amp *= voice.decay
                }
                voices[v] = voice
            }
            voices.removeAll { $0.amp < 0.0005 }
        }
        for i in 0..<n { out[i] = max(-1, min(1, out[i])) }
    }
}
