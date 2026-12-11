import MetalKit
import SwiftUI

struct MetalHost: UIViewRepresentable {
    let session: GameSession
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        v.isMultipleTouchEnabled = true
        v.framebufferOnly = true
        session.attach(v)
        return v
    }
    func updateUIView(_ uiView: MTKView, context: Context) { session.applySettings() }
}

struct PlayerView: View {
    let entry: GameEntry
    @StateObject private var session: GameSession
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    init(entry: GameEntry) {
        self.entry = entry
        _session = StateObject(wrappedValue: GameSession(entry: entry))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            MetalHost(session: session).ignoresSafeArea()
            hud
            TouchLayer(input: session.input, onPause: { session.setPaused(true, reason: "touch") })
            if session.paused || session.fault != nil { pauseMenu }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onChange(of: phase) { _, p in if p != .active { session.setPaused(true, reason: "scene \(p)") } }
    }

    private var hud: some View {
        VStack {
            HStack(alignment: .top) {
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(session.hud.score)").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                        .accessibilityIdentifier("score")
                    Text("Terbaik \(session.hud.best)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if session.hud.over != 0 && !session.paused {
                Text("Selesai · tekan ↻ atau tombol X/Y untuk ulang")
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 90)
            }
            if settings.showFPS {
                Text(session.perfLine)
                    .accessibilityIdentifier("perf")
                    .accessibilityValue(session.debugLine)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .allowsHitTesting(false)
    }

    private var pauseMenu: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 12) {
                if let fault = session.fault {
                    Label("Modul berhenti", systemImage: "exclamationmark.octagon.fill")
                        .accessibilityIdentifier("fault")
                        .font(.headline).foregroundStyle(Palette.blocked)
                    Text(fault).font(.footnote.monospaced()).multilineTextAlignment(.center).foregroundStyle(.secondary)
                } else {
                    Text("Dijeda").font(.title3.weight(.semibold))
                    Button { session.setPaused(false, reason: "menu") } label: {
                        Label("Lanjutkan", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    HStack {
                        ForEach(1...3, id: \.self) { slot in
                            Menu {
                                Button("Simpan ke slot \(slot)") { session.save(slot: slot) }
                                Button("Muat slot \(slot)") { if session.load(slot: slot) { session.setPaused(false, reason: "load") } }
                            } label: {
                                Text("Slot \(slot)").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Button { session.restart(); session.setPaused(false, reason: "restart") } label: {
                        Label("Mulai ulang", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                }
                Button(role: .destructive) {
                    session.end()
                    dismiss()
                } label: {
                    Label("Kembali ke pustaka", systemImage: "xmark").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
                .accessibilityIdentifier("quit")
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// Observes InputHub so the overlay hides only while a gamepad is actually in use.
private struct TouchLayer: View {
    @ObservedObject var input: InputHub
    @ObservedObject private var settings = AppSettings.shared
    let onPause: () -> Void
    var body: some View {
        if !(settings.hideTouchWithController && input.gamepadActive) {
            TouchControls(input: input, onPause: onPause)
        }
    }
}
