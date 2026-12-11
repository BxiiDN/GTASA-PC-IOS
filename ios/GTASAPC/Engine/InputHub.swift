import Foundation
import GameController
import UIKit

/// Merges touch, Bluetooth gamepads (MFi, Xbox, DualShock/DualSense via
/// GameController) and hardware keyboards into one input snapshot that the
/// engine polls once per fixed tick.
final class InputHub: NSObject, ObservableObject {
    struct Snapshot {
        var stickX: Float = 0   // -1...1
        var stickY: Float = 0   // -1...1 (down is positive, like screen space)
        var fire = false
        var restart = false
        var pausePressed = false
    }

    @Published private(set) var controllerName: String?
    @Published private(set) var keyboardConnected = false
    /// True once a connected pad actually produced input; touch controls hide only then.
    @Published private(set) var gamepadInUse = false

    // touch state, written from the main thread by TouchControls
    var touchStick = CGVector.zero
    var touchFire = false
    var touchRestart = false

    private var pauseLatch = false
    private let settings = AppSettings.shared

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(controllersChanged), name: .GCControllerDidConnect, object: nil)
        nc.addObserver(self, selector: #selector(controllersChanged), name: .GCControllerDidDisconnect, object: nil)
        nc.addObserver(self, selector: #selector(keyboardsChanged), name: .GCKeyboardDidConnect, object: nil)
        nc.addObserver(self, selector: #selector(keyboardsChanged), name: .GCKeyboardDidDisconnect, object: nil)
        attach(GCController.controllers().first { $0.extendedGamepad != nil })
        keyboardConnected = GCKeyboard.coalesced != nil
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    deinit {
        GCController.stopWirelessControllerDiscovery()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func controllersChanged() {
        DispatchQueue.main.async { self.attach(GCController.controllers().first { $0.extendedGamepad != nil }) }
    }

    @objc private func keyboardsChanged() {
        DispatchQueue.main.async { self.keyboardConnected = GCKeyboard.coalesced != nil }
    }

    private func attach(_ c: GCController?) {
        guard let c, let pad = c.extendedGamepad else {
            controllerName = nil
            return
        }
        controllerName = c.vendorName ?? "Gamepad"
        logInfo("input", "controller connected: \(controllerName ?? "?") (\(c.productCategory))")
        pad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { self?.pauseLatch = true }
        }
    }

    var gamepadActive: Bool { controllerName != nil && gamepadInUse }

    func consumePause() -> Bool {
        defer { pauseLatch = false }
        return pauseLatch
    }

    private func deadzoned(_ x: Float, _ y: Float) -> (Float, Float) {
        let dz = Float(settings.deadzone)
        let mag = (x * x + y * y).squareRoot()
        guard mag > dz else { return (0, 0) }
        let scaled = min(1, (mag - dz) / (1 - dz))
        return (x / mag * scaled, y / mag * scaled)
    }

    func poll() -> Snapshot {
        var s = Snapshot()
        var x = Float(touchStick.dx), y = Float(touchStick.dy)
        s.fire = touchFire
        s.restart = touchRestart

        if let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad {
            let lx = pad.leftThumbstick.xAxis.value, ly = -pad.leftThumbstick.yAxis.value
            let dx = (pad.dpad.right.isPressed ? 1 : 0) - (pad.dpad.left.isPressed ? 1 : 0)
            let dy = (pad.dpad.down.isPressed ? 1 : 0) - (pad.dpad.up.isPressed ? 1 : 0)
            if abs(lx) + abs(ly) > abs(x) + abs(y) { x = lx; y = ly }
            if dx != 0 || dy != 0 { x = Float(dx); y = Float(dy) }
            s.fire = s.fire || pad.buttonA.isPressed || pad.rightTrigger.value > 0.3
            s.restart = s.restart || pad.buttonX.isPressed || pad.buttonY.isPressed
            let padActivity = abs(lx) > 0.3 || abs(ly) > 0.3 || dx != 0 || dy != 0 || pad.buttonA.isPressed
            if padActivity && !gamepadInUse { gamepadInUse = true }
        }
        if (touchStick != .zero || touchFire) && gamepadInUse { gamepadInUse = false }
        if let kb = GCKeyboard.coalesced?.keyboardInput {
            func down(_ k: GCKeyCode) -> Bool { kb.button(forKeyCode: k)?.isPressed ?? false }
            let kx: Float = (down(.keyD) || down(.rightArrow) ? 1 : 0) - (down(.keyA) || down(.leftArrow) ? 1 : 0)
            let ky: Float = (down(.keyS) || down(.downArrow) ? 1 : 0) - (down(.keyW) || down(.upArrow) ? 1 : 0)
            if kx != 0 || ky != 0 { x = kx; y = ky }
            s.fire = s.fire || down(.spacebar)
            s.restart = s.restart || down(.returnOrEnter)
            if down(.escape) { pauseLatch = true }
        }
        (x, y) = deadzoned(max(-1, min(1, x)), max(-1, min(1, y)))
        if settings.invertY { y = -y }
        s.stickX = x
        s.stickY = y
        s.pausePressed = consumePause()
        return s
    }
}
