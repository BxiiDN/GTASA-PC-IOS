import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var s: AppSettings
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Skala resolusi")
                        Spacer()
                        Text("\(Int(s.resolutionScale * 100))%").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: $s.resolutionScale, in: 0.5...1.0, step: 0.05)
                }
                Picker("Batas FPS", selection: $s.frameCapRaw) {
                    ForEach(AppSettings.FrameCap.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Skala bilangan bulat (piksel tajam)", isOn: $s.integerScaling)
                Toggle("Tampilkan FPS dan waktu frame", isOn: $s.showFPS)
            } header: { Text("Grafis") } footer: {
                Text("120 FPS hanya berlaku di layar ProMotion. Resolusi lebih rendah mengurangi beban GPU dan panas.")
            }

            Section("Kontrol") {
                LabeledSlider(title: "Opasitas kontrol sentuh", value: $s.controlOpacity, range: 0.15...1, format: "%.0f%%", scale: 100)
                LabeledSlider(title: "Ukuran kontrol", value: $s.controlScale, range: 0.7...1.4, format: "%.0f%%", scale: 100)
                LabeledSlider(title: "Zona mati stik", value: $s.deadzone, range: 0...0.4, format: "%.0f%%", scale: 100)
                Toggle("Stik di kanan", isOn: $s.swapSides)
                Toggle("Balik sumbu Y", isOn: $s.invertY)
                Toggle("Sembunyikan kontrol sentuh saat gamepad terhubung", isOn: $s.hideTouchWithController)
                Toggle("Getaran (haptic)", isOn: $s.haptics)
                NavigationLink("Gamepad dan keyboard") { ControllerInfoView() }
            }

            Section("Audio") {
                LabeledSlider(title: "Volume", value: $s.volume, range: 0...1, format: "%.0f%%", scale: 100)
            }

            Section {
                Toggle("Simpan otomatis saat keluar", isOn: $s.autosaveOnExit)
                LabeledContent("Ruang kosong", value: ByteCountFormatter.string(Storage.freeBytes()))
            } header: { Text("Penyimpanan") } footer: {
                Text("Simpanan otomatis memakai slot 0. Simpanan lama selalu disalin ke .bak sebelum ditimpa.")
            }

            Section("Tentang") {
                NavigationLink("Diagnostik perangkat") { DiagnosticsView() }
                LabeledContent("Versi", value: Diagnostics.appVersion)
                Button("Kembalikan pengaturan bawaan", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Pengaturan")
        .confirmationDialog("Kembalikan semua pengaturan ke bawaan?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Kembalikan", role: .destructive) { s.resetToDefaults() }
        }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String
    var scale: Double = 1
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value * scale)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
        }
    }
}

struct ControllerInfoView: View {
    @StateObject private var hub = InputHub()
    var body: some View {
        List {
            Section("Terhubung") {
                LabeledContent("Gamepad", value: hub.controllerName ?? "tidak ada")
                LabeledContent("Keyboard", value: hub.keyboardConnected ? "terhubung" : "tidak ada")
            }
            Section("Pemetaan Neon Drift") {
                LabeledContent("Gerak", value: "Stik kiri / D-pad / WASD")
                LabeledContent("Tembak", value: "A / R2 / Spasi")
                LabeledContent("Ulang", value: "X atau Y / Enter")
                LabeledContent("Jeda", value: "Menu / Esc")
            }
            Section {
                Text("Pasangkan gamepad Bluetooth (DualSense, DualShock 4, Xbox, MFi) lewat Pengaturan iOS > Bluetooth. Pemetaan GTA San Andreas akan ditambahkan bersama modulnya.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Gamepad")
    }
}
