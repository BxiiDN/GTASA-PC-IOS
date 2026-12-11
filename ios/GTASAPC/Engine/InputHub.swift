import Foundation
import GameController
import UIKit

/// Merges touch, Bluetooth gamepads (MFi, Xbox, DualShock/DualSense via
/// GameController) and hardware keyboards into one input snapshot that the
/// engine polls once per fixed tick.
final class InputHub: ObservableObject {
    struct Snapshot {
        var stickX: Float = 0   // -1...1
        var stickY: Float = 0   // -1...1 (down is positive, like screen space)
        var fire = false
        var restart = false
        var pausePressed = false
    }

    @Published private(set) var controllerName: String?
    @Published private(set) var keyboardConnected = false

    // touch state, written from the main thread by TouchControls
    var touchStick = CGVector.zero
    var touchFire = false
    var touchRestart = false

    private var pauseLatch = false
    private var observers: [NSObjectProtocol] = []
    private let settings = AppSettings.shared

    init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            self?.attach(n.object as? GCController)
        })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.attach(GCController.controllers().first)
        })
        observers.append(nc.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.keyboardConnected = true
        })
        observers.append(nc.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.keyboardConnected = GCKeyboard.coalesced != nil
        })
        attach(GCController.controllers().first)
        keyboardConnected = GCKeyboard.coalesced != nil
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    deinit {
        GCController.stopWirelessControllerDiscovery()
        observers.forEach(NotificationCenter.default.removeObserver)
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

    var gamepadActive: Bool { controllerName != nil }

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
        }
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
