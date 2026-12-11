import Foundation
import SwiftUI

/// User settings persisted in UserDefaults. Engines read a snapshot at launch
/// and observe changes while running.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum FrameCap: Int, CaseIterable, Identifiable {
        case fps30 = 30, fps60 = 60, fps120 = 120
        var id: Int { rawValue }
        var label: String { "\(rawValue) FPS" }
    }

    @AppStorage("gfx.resolutionScale") var resolutionScale: Double = 1.0
    @AppStorage("gfx.frameCap") var frameCapRaw: Int = 60
    @AppStorage("gfx.showFPS") var showFPS: Bool = true
    @AppStorage("gfx.integerScaling") var integerScaling: Bool = false
    @AppStorage("ctl.opacity") var controlOpacity: Double = 0.55
    @AppStorage("ctl.scale") var controlScale: Double = 1.0
    @AppStorage("ctl.deadzone") var deadzone: Double = 0.12
    @AppStorage("ctl.invertY") var invertY: Bool = false
    @AppStorage("ctl.swapSides") var swapSides: Bool = false
    @AppStorage("ctl.hideTouchWithController") var hideTouchWithController: Bool = true
    @AppStorage("ctl.haptics") var haptics: Bool = true
    @AppStorage("audio.volume") var volume: Double = 0.8
    @AppStorage("save.autosave") var autosaveOnExit: Bool = true

    var frameCap: FrameCap {
        get { FrameCap(rawValue: frameCapRaw) ?? .fps60 }
        set { frameCapRaw = newValue.rawValue }
    }

    func resetToDefaults() {
        resolutionScale = 1.0; frameCapRaw = 60; showFPS = true; integerScaling = false
        controlOpacity = 0.55; controlScale = 1.0; deadzone = 0.12; invertY = false
        swapSides = false; hideTouchWithController = true; haptics = true
        volume = 0.8; autosaveOnExit = true
    }
}
